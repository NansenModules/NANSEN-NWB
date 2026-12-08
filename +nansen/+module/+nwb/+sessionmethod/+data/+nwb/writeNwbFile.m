function varargout = writeNwbFile(sessionObject, varargin)
%writeNwbFile - Write an NWB file for a session
%
%   This method requires an NWB Configuration File to be present. This file
%   can be created from tools -> Configure NWB File. It is also possible to
%   customize the NWB Configuration for individual sessions by running the
%   session method from data -> nwb -> Customize NWB Configuration.
%
%   Use the 'ConfigurationFileName' parameter to select a specific
%   configuration file when multiple NWB configuration files are present.
%
%   Metadata is pulled from wherever the project holds it: the session
%   supplies the identifier and start time, the Subject metatable (when
%   the project keeps one) supplies age, sex and genotype, a SubjectAge
%   column on the session table supplies the age at that session, and a
%   nwb_metadata_defaults.json next to the configuration supplies what
%   every conversion shares — institution, experimenter, keywords and the
%   like. Values from the session win over the defaults.
%
%   A session whose folder records no time of day gets its start time
%   from the first data item a NeuroConv interface converts, since such
%   an interface reads the recording's header. A header time without a
%   UTC offset is taken to be in the 'TimeZone' parameter's zone, the zone
%   the session's own date and time are read in. Set 'PythonExecutable'
%   to the Python that has NeuroConv when MATLAB is not configured for it.
%   A project that knows better, because its files hold the start time
%   in a form NeuroConv does not read, sets 'SessionStartTimeFcn' to a
%   function of the session object returning a zoned datetime, or
%   provides that function as <projectName>.nwb.getSessionStartTime,
%   which is used when the parameter is left empty; it is asked first.
%
%   The file is written to the session's folder as
%   sub-<subjectID>_ses-<sessionID>.nwb. A project that names its files
%   otherwise sets 'OutputPathFcn' to a function of the session object
%   returning the full path, or provides that function as
%   <projectName>.nwb.getOutputPath, which is used when the parameter is
%   left empty. nansen.module.sharebrain.utility.bids.sessionFilePath
%   builds such a path from BIDS entities.
%
%   A session can be split into several files, for example one per run.
%   'FileGroupsFcn', or the project's <projectName>.nwb.getFileGroups,
%   is a function of the session object returning a struct array with
%   one element per file: Name, and optionally OutputPath, Items (the
%   variable names of the data items in that file), DataFcn (a
%   function of a variable name returning that file's part of the data),
%   Metadata (a struct with any of the sections SessionMetadata,
%   SubjectMetadata and GeneralMetadata, laid over the session's metadata
%   for that file, such as a description of the run) and ConverterArgs
%   (a struct with one field per variable name, each a struct of
%   converter arguments laid over that item's own for that file).
%   Each file gets the session's identifier with _<Name> appended; a
%   group whose Name is empty keeps the session's identifier and path, so
%   a project can use one group to choose the items, metadata and
%   arguments of a session's single file. A struct array with the field
%   Name and no elements means the session writes no file, as for a
%   session whose data is written with another session's.
%
%   By default a data item that fails to convert stops the export and
%   leaves the previous file as it was. Set 'OnItemError' to "continue" to
%   convert the other items, write the file without the failed ones, and
%   raise nansen:nwb:itemsFailed at the end.
%
%   The method itself only assembles the configuration for this session and
%   hands it to the conversion runner. Everything about how data becomes
%   neurodata lives in the converters, and everything about how the file is
%   written lives in NWBFileConverter.
%
%   See also nansen.module.nwb.session.NWBSessionConfigBuilder,
%   nansen.module.nwb.conversion.NWBFileConverter

import nansen.session.SessionMethod

% % % % % % % % % % % % CONFIGURATION CODE BLOCK % % % % % % % % % % % %
% Create a struct of default parameters (if applicable) and specify one or
% more attributes (see nansen.session.SessionMethod.setAttributes) for
% details. You can use the local function "getDefaultParameters" at the
% bottom of this file to define default parameters.

    % % % Get struct of default parameters for function.
    params = getDefaultParameters();
    ATTRIBUTES = {'serial', 'queueable'};

% % % % % % % % % % % % % DEFAULT CODE BLOCK % % % % % % % % % % % % % %
% - - - - - - - - - - Please do not edit this part - - - - - - - - - - -

    % % % Initialization block for a session method function.

    if ~nargin && nargout > 0
        fcnAttributes = SessionMethod.setAttributes(params, ATTRIBUTES{:});
        varargout = {fcnAttributes};   return
    end

    % % % Parse name-value pairs from function input.
    params = utility.parsenvpairs(params, true, varargin);

% % % % % % % % % % % % % % CUSTOM CODE BLOCK % % % % % % % % % % % % % %

    currentProject = nansen.getCurrentProject();

    configurationFolderPath = currentProject.getConfigurationFolder('Subfolder', 'nwb');
    configurationFilePath = getConfigurationFilePath( ...
        configurationFolderPath, params.ConfigurationFileName);

    if ismissing(configurationFilePath)
        errordlg(['NWB conversion configuration was not found. Please run ', ...
            'the NWB Configuration under Tools -> NWB -> Configure NWB File.'])
        return
    end

    dataItems = loadConfiguredDataItems(configurationFilePath);

    % The subject record carries what the session does not: age or date
    % of birth, sex, genotype. Without at least an age, NWB Inspector
    % rates the file critically incomplete.
    subjectRecord = findSubjectRecord(currentProject, sessionObject);

    % A project can split a session into files, choose the items of its
    % one file, or say that it writes none.
    fileGroups = resolveFileGroups(params.FileGroupsFcn, string(currentProject.Name), sessionObject);
    if isfield(fileGroups, 'Name') && isempty(fileGroups)
        fprintf('Session ''%s'' has no NWB file of its own to write.\n', ...
            string(sessionObject.sessionID))
        if nargout > 0
            varargout = {strings(0, 1)};
        end
        return
    end

    % A session folder names a date but often no time; the recording's
    % header does, and a NeuroConv interface reads it.
    sessionStartTime = datetime.empty;
    startTimeFcn = resolveProjectFcn(params.SessionStartTimeFcn, ...
        string(currentProject.Name), "getSessionStartTime");
    if ~isempty(startTimeFcn)
        sessionStartTime = startTimeFcn(sessionObject);
    elseif ~hasTimeOfDay(sessionObject)
        sessionStartTime = startTimeFromRecording(sessionObject, dataItems, ...
            params.PythonExecutable, params.TimeZone);
    end

    config = nansen.module.nwb.session.NWBSessionConfigBuilder.buildConfig( ...
        sessionObject, dataItems, ...
        TimeZone=params.TimeZone, ...
        WriteMode=lower(string(params.WriteMode)), ...
        ProjectName=string(currentProject.Name), ...
        SubjectRecord=subjectRecord, ...
        SubjectAge=sessionSubjectAge(sessionObject), ...
        SessionStartTime=sessionStartTime, ...
        OutputPathFcn=resolveOutputPathFcn(params.OutputPathFcn, string(currentProject.Name)), ...
        MetadataDefaults=findMetadataDefaults(configurationFolderPath));

    % Checking the file is worth the Python round trip here: a session
    % export that is missing metadata a repository requires should say so
    % while the user is still looking at it.
    % Metadata entered in the configurator names linked instances, such
    % as a device or an electrode group, from the project's metadata
    % catalog. The resolver turns those names into objects in the file.
    defaultResolver = @(variableName) sessionObject.loadData(char(variableName));

    if isempty(fileGroups)
        nwbFilePath = convertOne(config, defaultResolver, params);
    else
        nwbFilePath = strings(numel(fileGroups), 1);
        for i = 1:numel(fileGroups)
            [groupConfig, resolver] = configForGroup(config, fileGroups(i), defaultResolver);
            nwbFilePath(i) = convertOne(groupConfig, resolver, params);
        end
    end

    if nargout > 0
        varargout = {nwbFilePath};
    end
end

function nwbFilePath = convertOne(config, dataResolver, params)
%convertOne - Write one file of the session

    converter = nansen.module.nwb.conversion.NWBFileConverter(config, ...
        DataResolver=dataResolver, ...
        MetadataResolver=@nansen.module.nwb.internal.resolveMetadata, ...
        OnItemError=params.OnItemError, ...
        Validate=params.Validate);

    nwbFilePath = converter.convert();
    fprintf('Finished writing file ''%s''\n', nwbFilePath)
end

function fileGroups = resolveFileGroups(groupsFcn, projectName, sessionObject)
%resolveFileGroups - The files the session is split into, or empty for one
%
%   The parameter, else the project's <projectName>.nwb.getFileGroups.
%   Empty without the field Name means one file for the session; empty
%   with it, no file at all.

    fileGroups = struct.empty;
    groupsFcn = resolveProjectFcn(groupsFcn, projectName, "getFileGroups");
    if isempty(groupsFcn)
        return
    end

    fileGroups = groupsFcn(sessionObject);
    if isempty(fileGroups) && ~isfield(fileGroups, 'Name')
        fileGroups = struct.empty;
        return
    end
    if ~isstruct(fileGroups) || ~isfield(fileGroups, 'Name')
        error("nansen:nwb:invalidFileGroups", ...
            ['A file groups function must return a struct array with at ', ...
             'least the field Name, and optionally OutputPath, Items, ', ...
             'DataFcn, Metadata and ConverterArgs.'])
    end
end

function [config, resolver] = configForGroup(config, fileGroup, defaultResolver)
%configForGroup - The session's configuration narrowed to one file group
%
%   A group has a Name, and may have an OutputPath (by default the
%   session's path with _<Name> before the extension, or the session's
%   path itself when Name is empty), Items (the
%   variable names of the data items it holds; all by default) and
%   DataFcn, a function of the variable name returning the group's data,
%   for a group that is one part, such as one run, of a variable. It
%   may also carry Metadata, sections laid over the session's metadata,
%   and ConverterArgs, per-variable arguments laid over the items' own.

    groupName = string(fileGroup.Name);
    if isempty(groupName) || ismissing(groupName)
        groupName = "";
    end

    if isfield(fileGroup, 'OutputPath') && strlength(string(fileGroup.OutputPath)) > 0
        config.OutputPath = string(fileGroup.OutputPath);
    elseif strlength(groupName) > 0
        [folder, name, extension] = fileparts(config.OutputPath);
        config.OutputPath = fullfile(folder, name + "_" + groupName + extension);
    end

    if isfield(fileGroup, 'Items') && ~isempty(fileGroup.Items)
        keep = ismember(string([config.DataItems.VariableName]), string(fileGroup.Items));
        config.DataItems = config.DataItems(keep);
    end

    if isfield(config.SessionMetadata, 'identifier') && strlength(groupName) > 0
        config.SessionMetadata.identifier = string(config.SessionMetadata.identifier) + "_" + groupName;
    end

    % What differs between the files of one session, such as the run a
    % file holds, is laid over the session's metadata. The identifier is
    % suffixed first, so a group that names its own identifier keeps it.
    if isfield(fileGroup, 'Metadata') && ~isempty(fileGroup.Metadata)
        config = applyGroupMetadata(config, fileGroup.Metadata, groupName);
    end

    if isfield(fileGroup, 'ConverterArgs') && ~isempty(fileGroup.ConverterArgs)
        config = applyGroupConverterArgs(config, fileGroup.ConverterArgs, groupName);
    end

    resolver = defaultResolver;
    if isfield(fileGroup, 'DataFcn') && ~isempty(fileGroup.DataFcn)
        resolver = fileGroup.DataFcn;
    end
end

function config = applyGroupMetadata(config, groupMetadata, groupName)
%applyGroupMetadata - Lay a file group's metadata sections over the session's

    import nansen.module.nwb.internal.deepMerge

    sectionNames = ["SessionMetadata", "SubjectMetadata", "GeneralMetadata"];
    if ~isstruct(groupMetadata) || ~isscalar(groupMetadata)
        error("nansen:nwb:invalidFileGroups", ...
            "The Metadata of file group '%s' must be a scalar struct.", groupName)
    end
    unknownFields = setdiff(string(fieldnames(groupMetadata)), sectionNames);
    if ~isempty(unknownFields)
        error("nansen:nwb:invalidFileGroups", ...
            ['The Metadata of file group ''%s'' has the section ''%s'', ', ...
             'but may only carry: %s.'], groupName, unknownFields(1), ...
            strjoin(sectionNames, ", "))
    end

    for sectionName = reshape(string(fieldnames(groupMetadata)), 1, [])
        config.(sectionName) = deepMerge(config.(sectionName), groupMetadata.(sectionName));
    end
end

function config = applyGroupConverterArgs(config, groupArgs, groupName)
%applyGroupConverterArgs - Lay a file group's converter arguments over its items'
%
%   An argument that only the file knows, such as which ROIs of a
%   recording are cells, is given here for the variable it belongs to.

    import nansen.module.nwb.internal.deepMerge

    if ~isstruct(groupArgs) || ~isscalar(groupArgs)
        error("nansen:nwb:invalidFileGroups", ...
            "The ConverterArgs of file group '%s' must be a scalar struct.", groupName)
    end

    variableNames = string([config.DataItems.VariableName]);
    for name = reshape(string(fieldnames(groupArgs)), 1, [])
        isMatch = variableNames == name;
        if ~any(isMatch)
            % The variable may have been left out of this file by Items.
            continue
        end
        for i = reshape(find(isMatch), 1, [])
            config.DataItems(i).ConverterArgs = deepMerge( ...
                config.DataItems(i).ConverterArgs, groupArgs.(name));
        end
    end
end

function fcn = resolveProjectFcn(fcn, projectName, functionName)
%resolveProjectFcn - The parameter, else the project's <projectName>.nwb.<functionName>
%
%   Empty when neither is given.

    if isempty(fcn) && strlength(projectName) > 0
        projectFcnName = projectName + ".nwb." + functionName;
        if ~isempty(which(projectFcnName))
            fcn = str2func(projectFcnName);
        end
    end
    if isempty(fcn)
        fcn = function_handle.empty;
    elseif ~isa(fcn, 'function_handle')
        fcn = str2func(char(fcn));
    end
end

function params = getDefaultParameters()
%getDefaultParameters Define the default parameters for this function
    params = struct();
    params.ConfigurationFileName = "";
    params.TimeZone = "local";
    params.WriteMode = 'Overwrite'; % 'Overwrite' | 'Append'
    params.Validate = true; % Check the written file against NWB Best Practices
    params.PythonExecutable = ""; % Python with NeuroConv, when MATLAB is not configured for it
    params.SessionStartTimeFcn = []; % Function of the session returning a zoned start time
    params.OutputPathFcn = []; % Function of the session returning the output file path
    params.FileGroupsFcn = []; % Function of the session returning the files to split it into
    params.OnItemError = "stop"; % "stop" | "continue": what a failing data item does
end

function tf = hasTimeOfDay(sessionObject)
%hasTimeOfDay - Whether the session records a usable time of day
%
%   NaT, blank text and a missing string all mean the folder recorded no
%   time, so the recording is asked instead.

    value = sessionObject.Time;
    if isempty(value)
        tf = false;
    elseif isdatetime(value)
        tf = ~all(isnat(value));
    elseif isstring(value) || ischar(value)
        text = string(value);
        tf = ~all(ismissing(text)) && any(strlength(strtrim(text(~ismissing(text)))) > 0);
    else
        tf = true;
    end
end

function ageText = sessionSubjectAge(sessionObject)
%sessionSubjectAge - The subject's age at this session, if the table has it
%
%   A session class that carries the subject's state, such as the
%   SHAREbrain session with its SubjectAge column, records the age at the
%   time of the session as text.

    ageText = "";
    if isprop(sessionObject, 'SubjectAge') && ~isempty(sessionObject.SubjectAge)
        ageText = string(sessionObject.SubjectAge);
    end
end

function sessionStartTime = startTimeFromRecording(sessionObject, dataItems, pythonExecutable, timeZone)
%startTimeFromRecording - Ask the first NeuroConv item's interface when it started
%
%   Returns an empty datetime when no item is converted by a NeuroConv
%   interface or none reports a start time; the builder then reports the
%   missing time with what to configure.
%
%   A header that wrote no UTC offset records the wall-clock time of the
%   acquisition computer. That time is given timeZone, the zone the
%   session's own date and time are read in, because the builder refuses
%   a start time without one.
%
%   The interface runs in the Python the item's converter will use, its
%   PythonExecutable converter argument, or pythonExecutable when the item
%   names none. MATLAB keeps the first Python it loads for the session, so
%   loading another one here would make the conversion itself fail.

    import nansen.module.nwb.session.NWBSessionConfigBuilder

    sessionStartTime = datetime.empty;
    registry = nansen.module.nwb.conversion.ConverterRegistry.instance();

    for i = 1:numel(dataItems)
        item = dataItems(i);
        item.SourceInfo = NWBSessionConfigBuilder.sourceInfoForItem(sessionObject, item);

        try
            descriptor = registry.resolveForItem(item);
        catch
            % An item no converter resolves is reported when it converts.
            continue
        end
        if descriptor.Source ~= "neuroconv"
            continue
        end

        % The arguments the conversion itself will pass, by the runner's
        % rule.
        converterArgs = nansen.module.nwb.internal.mergeConverterArgs( ...
            descriptor.DefaultConverterArgs, item.ConverterArgs);
        if ~isfield(converterArgs, "InterfaceClassName")
            % The raw NeuroConv entry takes its interface from the item;
            % without one there is nothing to ask.
            continue
        end
        itemPythonExecutable = string(nansen.module.nwb.conversion.getConverterArg( ...
            converterArgs, "PythonExecutable", ""));
        if strlength(itemPythonExecutable) == 0
            itemPythonExecutable = pythonExecutable;
        end
        try
            sourceArg = nansen.module.nwb.neuroconv.resolveSourceArg(item, converterArgs);
            sessionStartTime = nansen.module.nwb.neuroconv.readSessionStartTime( ...
                string(converterArgs.InterfaceClassName), sourceArg, ...
                PythonExecutable=itemPythonExecutable);
        catch cause
            % MATLAB keeps one Python for the session, so the conversion
            % would fail the same way; that is reported as it is.
            if cause.identifier == "nansen:nwb:pythonAlreadyLoaded"
                rethrow(cause)
            end
            warning("nansen:nwb:sessionStartTimeUnavailable", ...
                "The recording of '%s' could not say when it started: %s", ...
                item.VariableName, cause.message)
            continue
        end

        if ~isempty(sessionStartTime)
            if sessionStartTime.TimeZone == ""
                sessionStartTime.TimeZone = timeZone;
            end
            return
        end
    end
end

function subjectRecord = findSubjectRecord(currentProject, sessionObject)
%findSubjectRecord - Look the session's subject up in the Subject metatable
%
%   Returns [] when the project keeps no Subject metatable or the subject
%   is not in it. That is a metadata gap for the validation step to
%   report, not a reason the conversion cannot run.

    try
        subjectTable = currentProject.MetaTableCatalog.getMetaTable('Subject');
        subjectRecord = subjectTable.getMetaObjectById(sessionObject.subjectID);
    catch
        subjectRecord = [];
    end
end

function defaults = findMetadataDefaults(configurationFolderPath)
%findMetadataDefaults - Locate the project's metadata defaults, if any
%
%   The defaults file holds what every conversion in the project shares:
%   institution, lab, experimenter, keywords, species. See
%   nansen.module.nwb.config.loadMetadataDefaults for its format.

    defaultsFilePath = fullfile(configurationFolderPath, metadataDefaultsFilename());

    if isfile(defaultsFilePath)
        defaults = string(defaultsFilePath);
    else
        defaults = struct();
    end
end

function fileName = metadataDefaultsFilename()
%metadataDefaultsFilename - Name of the project metadata defaults file

    fileName = "nwb_metadata_defaults.json";
end

function dataItems = loadConfiguredDataItems(configurationFilePath)
%loadConfiguredDataItems - Read the configured items from a configuration file
%
%   Configurations are JSON. A pilot .mat configuration is still accepted
%   here because the configurator has not been moved over yet, but it is
%   converted on the spot rather than read, and the user is told to save
%   it in the current format.

    if endsWith(configurationFilePath, ".json")
        config = nansen.module.nwb.config.loadConfiguration(configurationFilePath);
        dataItems = config.DataItems;
        return
    end

    loaded = load(configurationFilePath);
    legacyConfig = nansen.module.nwb.config.convertLegacyConfiguration( ...
        loaded.nwbConfigurationData.DataItems);
    dataItems = legacyConfig.DataItems;

    warning("nansen:nwb:legacyConfigurationFile", ...
        ['''%s'' uses the pilot configuration format. It was converted for ', ...
         'this run. Re-save it from the configurator to store it as JSON.'], ...
        configurationFilePath)
end

function configurationFilePath = getConfigurationFilePath(configurationFolderPath, configurationFileName)
%getConfigurationFilePath - Find the configuration file to convert with

    defaultConfigurationFileName = "nwb_conversion_configuration";
    configurationFilePath = string(missing);
    configurationFileName = string(configurationFileName);

    if ~ismissing(configurationFileName) && strlength(configurationFileName) > 0
        requestedFilePath = string(fullfile(configurationFolderPath, configurationFileName));
        if isfile(requestedFilePath)
            configurationFilePath = requestedFilePath;
        else
            errordlg(sprintf('NWB conversion configuration "%s" was not found.', ...
                configurationFileName), 'Missing NWB Configuration')
        end
        return
    end

    availableFiles = [dir(fullfile(configurationFolderPath, '*.json')); ...
                      dir(fullfile(configurationFolderPath, '*.mat'))];

    % The metadata defaults live in the same folder but are not a
    % conversion configuration, so they are not offered as one.
    availableFiles = availableFiles( ...
        ~strcmp({availableFiles.name}, metadataDefaultsFilename()));

    if isempty(availableFiles)
        return
    end

    % A JSON configuration wins over a .mat of the same name, since the
    % .mat is the pilot version of the same configuration.
    defaultJsonPath = string(fullfile(configurationFolderPath, ...
        defaultConfigurationFileName + ".json"));
    defaultMatPath = string(fullfile(configurationFolderPath, ...
        defaultConfigurationFileName + ".mat"));

    if isfile(defaultJsonPath)
        configurationFilePath = defaultJsonPath;
    elseif isfile(defaultMatPath)
        configurationFilePath = defaultMatPath;
    elseif isscalar(availableFiles)
        configurationFilePath = string(fullfile(availableFiles(1).folder, availableFiles(1).name));
    elseif usejava('desktop')
        [selectedIndex, wasConfirmed] = listdlg( ...
            'ListString', {availableFiles.name}, ...
            'SelectionMode', 'single', ...
            'Name', 'Select NWB Configuration', ...
            'PromptString', 'Select an NWB conversion configuration to use:');

        if wasConfirmed && ~isempty(selectedIndex)
            configurationFilePath = string(fullfile( ...
                availableFiles(selectedIndex).folder, ...
                availableFiles(selectedIndex).name));
        end
    else
        error('nansen:nwb:ambiguousConfiguration', ...
            ['Multiple NWB configuration files were found. Specify ', ...
             '''ConfigurationFileName'' when running writeNwbFile without ', ...
             'a desktop session.'])
    end
end

function pathFcn = resolveOutputPathFcn(pathFcn, projectName)
%resolveOutputPathFcn - The parameter, else the project's own path function
%
%   A project names its files by providing <projectName>.nwb.getOutputPath.
%   Neither given: empty, and the builder uses its default path.

    pathFcn = resolveProjectFcn(pathFcn, projectName, "getOutputPath");
end
