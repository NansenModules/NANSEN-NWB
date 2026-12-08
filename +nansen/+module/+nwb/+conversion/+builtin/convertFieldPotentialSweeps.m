function nwbFile = convertFieldPotentialSweeps(context)
%convertFieldPotentialSweeps - Store one channel of a recording as extracellular sweeps
%   nwbFile = convertFieldPotentialSweeps(CONTEXT) writes each sweep of one
%   voltage channel of the recording in CONTEXT.Data as an ElectricalSeries
%   in the acquisition group. Each series is linked to one row of the
%   electrodes table, whose electrode group and device are created in the
%   file on first use and reused by later items, such as the other files
%   of a session recorded with the same electrode.
%
%   CONTEXT.Data is the struct an ABF file adapter returns: Data (samples x
%   channels x sweeps, or samples x channels for one sweep), SamplingRate,
%   ChannelNames, ChannelUnits and, optionally, Header. The samples are
%   stored as recorded, with data_conversion set so that they read as
%   volts.
%
%   CONTEXT.Data may also be a struct array, one element per file of a
%   recording split over several files. Sweeps are numbered on across the
%   files, and each file is placed on the session's timeline by its
%   StartTime field.
%
%   A recording with one sweep is stored under the item's name, unless
%   NumberSingleSweep is true. With several, each series is named by
%   SweepNameFormat.
%
%   Converter arguments:
%       ChannelName            - Name of the channel to store. Either this
%                                or ChannelIndex is required
%       ChannelIndex           - Index of the channel to store
%       DeviceMetadata         - name, description and manufacturer of the
%                                amplifier; the name defaults to "Amplifier"
%       ElectrodeGroupMetadata - name, description and location of the
%                                electrode; location is required and the
%                                name defaults to "field-electrode"
%       Filtering              - Filtering applied during recording, written
%                                to the series and the electrode row;
%                                defaults to "unknown"
%       SweepNameFormat        - sprintf format of a series name, given the
%                                sweep number; defaults to the item name
%                                followed by "_sweep%03d"
%       FirstSweepNumber       - Number of the first sweep; defaults to 1
%       NumberSingleSweep      - Name a recording of one sweep by
%                                SweepNameFormat too, as the later files of
%                                a multi-file session need; defaults to false
%       StartTimeOffset        - Seconds added to every sweep's start time;
%                                defaults to 0
%       AlignToStartTime       - Place each recording that has a StartTime
%                                at that time on the session's timeline;
%                                true by default
%
%   CONTEXT.Metadata goes into every series: description, comments and the
%   other properties of an ElectricalSeries. The properties this converter
%   computes are taken from the recording.
%
%   Errors:
%     nansen:nwb:invalidConverterInput - CONTEXT.Data is not such a struct,
%                     or the channel is not recorded in V, mV or uV.
%     nansen:nwb:invalidConverterArg - No channel, or no electrode
%                     location, is given, or the channel is not found.
%
%   See also nansen.module.nwb.conversion.builtin.convertPatchClampSweeps,
%   nansen.module.nwb.conversion.ConverterRegistry

    arguments
        context (1,1) struct
    end

    import nansen.module.nwb.conversion.getConverterArg

    recordings = context.Data;
    variableName = string(context.DataItem.VariableName);
    for i = 1:numel(recordings)
        assertRecording(recordings(i), variableName)
    end
    recording = recordings(1);

    args = context.ConverterArgs;
    channel = resolveChannel(args, string(recording.ChannelNames), size(recording.Data, 2), variableName);
    channelName = "ch" + channel;
    if channel <= numel(recording.ChannelNames)
        channelName = strtrim(string(recording.ChannelNames(channel)));
    end
    conversion = voltsPerUnit(string(recording.ChannelUnits(channel)), channelName, variableName);

    filtering = string(getConverterArg(args, "Filtering", "unknown"));
    firstSweepNumber = toNumber(getConverterArg(args, "FirstSweepNumber", 1));
    numberSingleSweep = toNumber(getConverterArg(args, "NumberSingleSweep", false)) ~= 0;
    startTimeOffset = toNumber(getConverterArg(args, "StartTimeOffset", 0));
    alignToStartTime = toNumber(getConverterArg(args, "AlignToStartTime", true)) ~= 0;
    baseName = string(context.Placement.Name);
    sweepNameFormat = string(getConverterArg(args, "SweepNameFormat", ""));
    if strlength(sweepNameFormat) == 0
        sweepNameFormat = baseName + "_sweep%03d";
    end

    nwbFile = context.NwbFile;
    device = getOrCreateDevice(nwbFile, getConverterArg(args, "DeviceMetadata", struct()));
    [electrodesTable, rowIndex, location] = getOrCreateElectrodeRow(nwbFile, ...
        getConverterArg(args, "ElectrodeGroupMetadata", struct()), device, filtering, variableName);

    electrodeRegion = types.hdmf_common.DynamicTableRegion( ...
        'table', types.untyped.ObjectView(electrodesTable), ...
        'description', char(sprintf("Field electrode in %s", location)), ...
        'data', int64(rowIndex));

    seriesMetadata = itemMetadata(context.Metadata);
    if ~isfield(seriesMetadata, "description")
        seriesMetadata.description = "Extracellular field potential";
    end
    if ~isfield(seriesMetadata, "comments")
        seriesMetadata.comments = sprintf("Recorded on channel %s", channelName);
    end
    metadataNvPairs = namedargs2cell(charStrings(seriesMetadata));

    totalSweeps = sum(arrayfun(@(r) size(r.Data, 3), recordings));
    sweepOffset = 0;

    for iRecording = 1:numel(recordings)
        recording = recordings(iRecording);
        samples = recording.Data;
        if ismatrix(samples)
            samples = reshape(samples, size(samples, 1), size(samples, 2), 1);
        end
        numSweeps = size(samples, 3);
        sweepStartTimes = sweepStartTimesOf(recording, numSweeps) + startTimeOffset;
        if alignToStartTime
            sweepStartTimes = sweepStartTimes + ...
                nansen.module.nwb.conversion.recordingStartOffset(recording, nwbFile, variableName);
        end

        for sweep = 1:numSweeps
            series = types.core.ElectricalSeries( ...
                'data', squeeze(samples(:, channel, sweep)), ...
                'electrodes', electrodeRegion, ...
                'data_conversion', conversion, ...
                'starting_time', sweepStartTimes(sweep), ...
                'starting_time_rate', recording.SamplingRate, ...
                'filtering', char(filtering), ...
                metadataNvPairs{:});

            if totalSweeps == 1 && ~numberSingleSweep
                name = baseName;
            else
                name = string(sprintf(sweepNameFormat, firstSweepNumber + sweepOffset + sweep - 1));
            end
            nwbFile.acquisition.set(char(name), series);
        end
        sweepOffset = sweepOffset + numSweeps;
    end
end

function assertRecording(recording, variableName)
%assertRecording - Require the struct an ABF adapter returns

    requiredFields = ["Data", "SamplingRate", "ChannelNames", "ChannelUnits"];
    if ~isstruct(recording) || ~isscalar(recording) || ~all(isfield(recording, requiredFields))
        error("nansen:nwb:invalidConverterInput", ...
            ['The field potential converter needs the struct an ABF file ', ...
             'adapter returns, with the fields %s, but ''%s'' is %s.'], ...
            strjoin(requiredFields, ", "), variableName, class(recording))
    end
    if ndims(recording.Data) > 3 || isempty(recording.Data) || ~isnumeric(recording.Data)
        error("nansen:nwb:invalidConverterInput", ...
            '''%s'' must hold samples x channels x sweeps of numbers.', variableName)
    end
end

function channel = resolveChannel(args, channelNames, numChannels, variableName)
%resolveChannel - Index of the channel the arguments name

    import nansen.module.nwb.conversion.getConverterArg

    name = string(getConverterArg(args, "ChannelName", ""));
    index = getConverterArg(args, "ChannelIndex", []);

    if strlength(name) > 0
        channel = find(strtrim(channelNames) == name, 1);
        if isempty(channel)
            error("nansen:nwb:invalidConverterArg", ...
                '''%s'' has no channel named "%s". Its channels are %s.', ...
                variableName, name, strjoin(strtrim(channelNames), ", "))
        end
    elseif ~isempty(index)
        channel = toNumber(index);
        if ~isscalar(channel) || channel < 1 || channel > numChannels
            error("nansen:nwb:invalidConverterArg", ...
                'ChannelIndex must be one channel from 1 to %d.', numChannels)
        end
    else
        error("nansen:nwb:invalidConverterArg", ...
            'Set ChannelName or ChannelIndex to the channel of the field electrode.')
    end
end

function conversion = voltsPerUnit(unit, channelName, variableName)
%voltsPerUnit - Factor from the recorded unit to volts

    switch strtrim(unit)
        case "V"
            conversion = 1;
        case "mV"
            conversion = 1e-3;
        case {"uV", "µV"}
            conversion = 1e-6;
        otherwise
            error("nansen:nwb:invalidConverterInput", ...
                ['Channel %s of ''%s'' is recorded in ''%s'', which is not a ', ...
                 'voltage (V, mV, uV), so it cannot be stored as an ElectricalSeries.'], ...
                channelName, variableName, unit)
    end
end

function startTimes = sweepStartTimesOf(recording, numSweeps)
%sweepStartTimesOf - Sweep start times in seconds from the recording start
%
%   Taken from the header's sweepStartInPts when it matches the sweeps.
%   Otherwise the sweeps are taken to follow each other without gaps.

    sweepDuration = size(recording.Data, 1) / recording.SamplingRate;
    startTimes = (0:numSweeps-1) * sweepDuration;

    if isfield(recording, "Header") && isstruct(recording.Header) ...
            && isfield(recording.Header, "sweepStartInPts") ...
            && numel(recording.Header.sweepStartInPts) == numSweeps
        startTimes = double(recording.Header.sweepStartInPts(:))' / recording.SamplingRate;
    end
end

function device = getOrCreateDevice(nwbFile, deviceMetadata)
%getOrCreateDevice - The amplifier, created on first use

    import nansen.module.nwb.conversion.getConverterArg

    name = string(getConverterArg(deviceMetadata, "name", "Amplifier"));
    if nwbFile.general_devices.isKey(char(name))
        device = nwbFile.general_devices.get(char(name));
        return
    end

    properties = rmfieldIfPresent(deviceMetadata, "name");
    nvPairs = namedargs2cell(charStrings(properties));
    device = types.core.Device(nvPairs{:});
    nwbFile.general_devices.set(char(name), device);
end

function [electrodesTable, rowIndex, location] = getOrCreateElectrodeRow(nwbFile, groupMetadata, device, filtering, variableName)
%getOrCreateElectrodeRow - The electrode's row in the electrodes table
%
%   The electrode group is created on first use. Its presence also says
%   whether its row exists, so a second item recorded with the same
%   electrode reuses the row rather than adding one.

    import nansen.module.nwb.conversion.getConverterArg

    groupName = string(getConverterArg(groupMetadata, "name", "field-electrode"));
    location = string(getConverterArg(groupMetadata, "location", ""));
    if strlength(location) == 0
        error("nansen:nwb:invalidConverterArg", ...
            'Set ElectrodeGroupMetadata.location for the field electrode of ''%s''.', variableName)
    end

    groupExists = nwbFile.general_extracellular_ephys.isKey(char(groupName));
    if groupExists
        electrodeGroup = nwbFile.general_extracellular_ephys.get(char(groupName));
    else
        description = string(getConverterArg(groupMetadata, "description", "field electrode"));
        electrodeGroup = types.core.ElectrodeGroup( ...
            'description', char(description), ...
            'location', char(location), ...
            'device', types.untyped.SoftLink(device));
        nwbFile.general_extracellular_ephys.set(char(groupName), electrodeGroup);
    end

    electrodesTable = nwbFile.general_extracellular_ephys_electrodes;
    if isempty(electrodesTable)
        electrodesTable = newElectrodesTable();
        nwbFile.general_extracellular_ephys_electrodes = electrodesTable;
    end

    if groupExists
        if isprop(electrodesTable, 'group_name') && ~isempty(electrodesTable.group_name)
            groupNames = string(electrodesTable.group_name.data); % NWB 2.9 and later
        else
            groupNames = string(electrodesTable.vectordata.get('group_name').data);
        end
        rowIndex = find(groupNames == groupName, 1) - 1;
        if ~isempty(rowIndex)
            return
        end
    end

    electrodesTable.addRow( ...
        'location', char(location), ...
        'group', types.untyped.ObjectView(electrodeGroup), ...
        'group_name', char(groupName), ...
        'filtering', char(filtering));
    rowIndex = numel(electrodesTable.id.data) - 1;
end

function electrodesTable = newElectrodesTable()
%newElectrodesTable - An empty electrodes table of the file's schema
%
%   NWB 2.9 made the electrodes table a type of its own. Earlier schemas
%   use a plain DynamicTable.

    columns = {'location', 'group', 'group_name', 'filtering'};
    if exist('types.core.ElectrodesTable', 'class') == 8
        electrodesTable = types.core.ElectrodesTable( ...
            'colnames', columns, 'description', 'all electrodes');
    else
        electrodesTable = types.hdmf_common.DynamicTable( ...
            'colnames', columns, 'description', 'all electrodes');
    end
end

function metadata = itemMetadata(metadata)
%itemMetadata - The item's metadata without empty fields or computed ones

    computedNames = ["data", "data_conversion", "starting_time", ...
        "starting_time_rate", "timestamps", "electrodes", "filtering"];

    for fieldName = string(fieldnames(metadata))'
        value = metadata.(fieldName);
        if isempty(value) || (isstring(value) && all(strlength(value) == 0))
            metadata = rmfield(metadata, fieldName);
        elseif any(computedNames == fieldName)
            warning("nansen:nwb:metadataIgnored", ...
                ['%s is taken from the recording or the converter arguments, ', ...
                 'so the value in the item''s metadata is ignored.'], fieldName)
            metadata = rmfield(metadata, fieldName);
        end
    end
end

function value = toNumber(value)
%toNumber - A numeric argument, also when it came as text
%
%   An argument taken from the session, as ${session.<name>}, arrives as
%   text, and double('3') is the character code 51, not 3.

    if ischar(value) || isstring(value)
        text = lower(strtrim(string(value)));
        if any(text == ["true", "false"])
            value = double(text == "true");
        else
            value = str2double(text);
        end
    else
        value = double(value);
    end
end

function S = rmfieldIfPresent(S, fieldName)
    if isfield(S, fieldName)
        S = rmfield(S, fieldName);
    end
end

function S = charStrings(S)
%charStrings - Give matnwb the text shape it expects

    fieldNames = fieldnames(S);
    for i = 1:numel(fieldNames)
        value = S.(fieldNames{i});
        if isstring(value) && isscalar(value)
            S.(fieldNames{i}) = char(value);
        end
    end
end
