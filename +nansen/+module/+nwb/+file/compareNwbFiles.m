function differences = compareNwbFiles(referenceFile, candidateFile, options)
%compareNwbFiles - List where two NWB files differ in content
%   DIFFERENCES = compareNwbFiles(referenceFile, candidateFile) walks both
%   files as HDF5 and returns one table row for each group, dataset or
%   attribute that is missing from one file, or that differs in type,
%   size or value. The table is empty when the files hold the same
%   content.
%
%   This is meant for refactoring a conversion. Convert a session with the
%   old code, keep that file as the reference, convert again with the new
%   code, and compare the two. Values that change on every write, such as
%   file_create_date and the object_id of each object, are ignored by
%   default.
%
%   compareNwbFiles(...) with no output prints a summary instead.
%
%   compareNwbFiles(..., IgnorePattern=PATTERNS) skips each path that
%   matches one of the regular expressions in PATTERNS. Paths of
%   attributes are written as <object path>@<attribute name>. The default
%   ignores /file_create_date, every object_id attribute, and the cached
%   schema in /specifications. Pass [] to compare everything.
%
%   compareNwbFiles(..., AbsTol=T, RelTol=R) accepts numeric values that
%   are within T, or within R relative to the reference value. Both
%   default to 0, an exact match. NaN equals NaN.
%
%   compareNwbFiles(..., MaxElements=N) compares only the sizes of
%   datasets with more than N elements, and says so in the table. The
%   default is Inf.
%
%   A missing or extra group or dataset is reported once, without its
%   attributes and children.
%
%   The table has the columns:
%       Path       - Path in the file, with @ before an attribute name
%       Kind       - "group", "dataset" or "attribute"
%       Difference - "missing", "extra", "datatype", "size", "value" or
%                    "not compared"
%       Reference  - Short description of the reference value
%       Candidate  - Short description of the candidate value
%
%   Object references are compared by the path they point to where MATLAB
%   reports one. Otherwise only their size is compared, since the raw
%   reference bytes differ between files that hold the same content.
%
%   Example: Check a refactored conversion against the old output
%       d = nansen.module.nwb.file.compareNwbFiles( ...
%           "reference/sub-01_ses-01.nwb", "new/sub-01_ses-01.nwb");
%       disp(d)
%
%   See also nansen.module.nwb.neuroconv.inspectFile

    arguments
        referenceFile (1,1) string {mustBeFile}
        candidateFile (1,1) string {mustBeFile}
        options.IgnorePattern string = [ ...
            "^/file_create_date$", ...
            "@object_id$", ...
            "^/specifications(/|@|$)"]
        options.AbsTol (1,1) double {mustBeNonnegative} = 0
        options.RelTol (1,1) double {mustBeNonnegative} = 0
        options.MaxElements (1,1) double {mustBePositive} = Inf
    end

    referenceEntries = collectEntries(referenceFile, options.IgnorePattern);
    candidateEntries = collectEntries(candidateFile, options.IgnorePattern);

    rows = cell(0, 5);

    referencePaths = string(keys(referenceEntries));
    candidatePaths = string(keys(candidateEntries));

    for path = topLevelPaths(setdiff(referencePaths, candidatePaths))
        entry = referenceEntries(path);
        rows(end+1, :) = {path, entry.Kind, "missing", describeEntry(entry), "<none>"}; %#ok<AGROW>
    end

    for path = topLevelPaths(setdiff(candidatePaths, referencePaths))
        entry = candidateEntries(path);
        rows(end+1, :) = {path, entry.Kind, "extra", "<none>", describeEntry(entry)}; %#ok<AGROW>
    end

    for path = intersect(referencePaths, candidatePaths)
        refEntry = referenceEntries(path);
        newEntry = candidateEntries(path);
        difference = compareEntries(refEntry, newEntry, ...
            referenceFile, candidateFile, options);
        if difference.Kind ~= ""
            rows(end+1, :) = {path, refEntry.Kind, difference.Kind, ...
                difference.Reference, difference.Candidate}; %#ok<AGROW>
        end
    end

    differences = cell2table(rows, 'VariableNames', ...
        ["Path", "Kind", "Difference", "Reference", "Candidate"]);
    if ~isempty(rows)
        differences.Path = string(differences.Path);
        differences.Kind = string(differences.Kind);
        differences.Difference = string(differences.Difference);
        differences.Reference = string(differences.Reference);
        differences.Candidate = string(differences.Candidate);
        differences = sortrows(differences, "Path");
    end

    if nargout == 0
        printSummary(differences, referenceFile, candidateFile)
        clear differences
    end
end

function paths = topLevelPaths(paths)
%topLevelPaths Leave out paths inside another path of the list
%   An object that is missing or extra takes its attributes and children
%   with it, so only the object itself is reported.
    paths = reshape(paths, 1, []);
    isInside = false(size(paths));
    for i = 1:numel(paths)
        isInside(i) = any(startsWith(paths(i), [paths + "/", paths + "@"]));
    end
    paths = paths(~isInside);
end

function entries = collectEntries(filePath, ignorePattern)
%collectEntries Map each path in the file to what is known about it
    entries = containers.Map('KeyType', 'char', 'ValueType', 'any');
    info = h5info(filePath, "/");
    addGroup(info)

    function addGroup(groupInfo)
        groupPath = string(groupInfo.Name);
        addEntry(groupPath, struct('Kind', "group", 'Class', "", ...
            'ReferenceFields', string.empty, ...
            'Size', [], 'Value', [], 'HasValue', false))
        addAttributes(groupPath, groupInfo.Attributes)

        for i = 1:numel(groupInfo.Datasets)
            datasetInfo = groupInfo.Datasets(i);
            datasetPath = joinPath(groupPath, datasetInfo.Name);
            [className, referenceFields] = datatypeClass(datasetInfo.Datatype);
            addEntry(datasetPath, struct('Kind', "dataset", ...
                'Class', className, 'ReferenceFields', referenceFields, ...
                'Size', datasetInfo.Dataspace.Size, ...
                'Value', [], 'HasValue', false))
            addAttributes(datasetPath, datasetInfo.Attributes)
        end

        for i = 1:numel(groupInfo.Groups)
            addGroup(groupInfo.Groups(i))
        end

        % Links (soft and external) are reported by the path they hold
        for i = 1:numel(groupInfo.Links)
            linkInfo = groupInfo.Links(i);
            addEntry(joinPath(groupPath, linkInfo.Name), struct( ...
                'Kind', "link", 'Class', string(linkInfo.Type), ...
                'ReferenceFields', string.empty, ...
                'Size', [], 'Value', strjoin(string(linkInfo.Value), " "), 'HasValue', true))
        end
    end

    function addAttributes(objectPath, attributes)
        for i = 1:numel(attributes)
            attributeInfo = attributes(i);
            addEntry(objectPath + "@" + string(attributeInfo.Name), struct( ...
                'Kind', "attribute", ...
                'Class', datatypeClass(attributeInfo.Datatype), ...
                'ReferenceFields', string.empty, ...
                'Size', attributeInfo.Dataspace.Size, ...
                'Value', {attributeInfo.Value}, 'HasValue', true))
        end
    end

    function addEntry(path, entry)
        if any(arrayfun(@(p) ~isempty(regexp(path, p, 'once')), ignorePattern))
            return
        end
        entry.Path = path;
        entries(char(path)) = entry;
    end
end

function difference = compareEntries(refEntry, newEntry, referenceFile, candidateFile, options)
%compareEntries Find the first way two entries at the same path differ
    difference = struct('Kind', "", 'Reference', "", 'Candidate', "");

    if refEntry.Kind ~= newEntry.Kind
        difference = makeDifference("datatype", refEntry.Kind, newEntry.Kind);
        return
    end

    if refEntry.Kind == "group"
        return
    end

    if refEntry.Kind == "link"
        if refEntry.Value ~= newEntry.Value
            difference = makeDifference("value", refEntry.Value, newEntry.Value);
        end
        return
    end

    if refEntry.Class ~= newEntry.Class
        difference = makeDifference("datatype", refEntry.Class, newEntry.Class);
        return
    end

    if ~isequal(refEntry.Size, newEntry.Size)
        difference = makeDifference("size", ...
            mat2str(refEntry.Size), mat2str(newEntry.Size));
        return
    end

    if refEntry.Kind == "dataset"
        if prod(refEntry.Size) > options.MaxElements
            difference = makeDifference("not compared", ...
                sprintf("%d elements, over MaxElements", prod(refEntry.Size)), "");
            return
        end
        refValue = h5read(referenceFile, refEntry.Path);
        newValue = h5read(candidateFile, newEntry.Path);
    else
        refValue = refEntry.Value;
        newValue = newEntry.Value;
    end

    if refEntry.Class == "H5T_REFERENCE" && ~isTextLike(refValue)
        % Raw reference bytes differ between files with the same content
        return
    end

    if isstruct(refValue) && isstruct(newValue) && ~isempty(refEntry.ReferenceFields)
        refValue = rmfield(refValue, intersect(fieldnames(refValue), refEntry.ReferenceFields));
        newValue = rmfield(newValue, intersect(fieldnames(newValue), refEntry.ReferenceFields));
    end

    if ~valuesMatch(refValue, newValue, options)
        difference = makeDifference("value", ...
            summarizeValue(refValue), summarizeValue(newValue));
    end

    function d = makeDifference(kind, refText, newText)
        d = struct('Kind', string(kind), ...
            'Reference', string(refText), 'Candidate', string(newText));
    end
end

function tf = valuesMatch(a, b, options)
%valuesMatch Compare two values read from HDF5, with numeric tolerance
    if isstruct(a) && isstruct(b)
        % A compound dataset: compare field by field
        fieldsA = sort(string(fieldnames(a)));
        fieldsB = sort(string(fieldnames(b)));
        if ~isequal(fieldsA, fieldsB)
            tf = false; return
        end
        for name = fieldsA'
            if ~valuesMatch(a.(name), b.(name), options)
                tf = false; return
            end
        end
        tf = true;

    elseif isTextLike(a) || isTextLike(b)
        tf = isTextLike(a) && isTextLike(b) && isequal(toText(a), toText(b));

    elseif (isnumeric(a) || islogical(a)) && (isnumeric(b) || islogical(b))
        if ~isequal(size(a), size(b))
            tf = false; return
        end
        a = double(a(:));
        b = double(b(:));
        bothNaN = isnan(a) & isnan(b);
        tolerance = max(options.AbsTol, options.RelTol .* abs(a));
        tf = all(bothNaN | abs(a - b) <= tolerance);

    else
        tf = isequaln(a, b);
    end
end

function tf = isTextLike(value)
    tf = ischar(value) || isstring(value) || iscellstr(value);
end

function text = toText(value)
%toText Text in a single form, whatever form h5read returned it in
    text = string(value);
    text = strip(text, "right", char(0)); % fixed-length strings are padded
    text = text(:);
end

function text = summarizeValue(value)
%summarizeValue Short description of a value for the table
    if isTextLike(value)
        text = toText(value);
        if numel(text) == 1
            text = shorten(text);
        else
            text = sprintf("%d strings, first ""%s""", numel(text), shorten(text(1)));
        end
    elseif (isnumeric(value) || islogical(value)) && numel(value) <= 6
        text = string(mat2str(value, 8));
    elseif isnumeric(value)
        values = double(value(:));
        text = sprintf("%s %s, min %g, max %g, mean %g", ...
            mat2str(size(value)), class(value), ...
            min(values), max(values), mean(values, 'omitnan'));
    elseif isstruct(value)
        text = sprintf("compound with fields %s", strjoin(string(fieldnames(value)), ", "));
    else
        text = sprintf("%s %s", mat2str(size(value)), class(value));
    end
    text = string(text);
end

function text = shorten(text)
    if strlength(text) > 80
        text = extractBefore(text, 78) + "...";
    end
end

function text = describeEntry(entry)
    switch entry.Kind
        case "group"
            text = "group";
        case "link"
            text = "link to " + entry.Value;
        otherwise
            text = sprintf("%s %s", entry.Class, mat2str(entry.Size));
    end
    text = string(text);
end

function [className, referenceFields] = datatypeClass(datatype)
%datatypeClass Datatype class, with the members of a compound type
%   referenceFields names the members of a compound type that hold object
%   references, whose raw values differ between files with the same
%   content.
    className = string(datatype.Class);
    referenceFields = string.empty;
    if className ~= "H5T_COMPOUND" || ~isstruct(datatype.Type)
        return
    end
    members = datatype.Type;
    if isfield(members, 'Member')
        members = members.Member;
    end
    if ~all(isfield(members, ["Name", "Datatype"]))
        return
    end
    memberNames = string({members.Name});
    memberClasses = arrayfun(@(m) string(m.Datatype.Class), members);
    className = className + "(" + strjoin(memberNames + ":" + memberClasses, ",") + ")";
    referenceFields = memberNames(memberClasses == "H5T_REFERENCE");
end

function path = joinPath(groupPath, name)
    if groupPath == "/"
        path = "/" + string(name);
    else
        path = groupPath + "/" + string(name);
    end
end

function printSummary(differences, referenceFile, candidateFile)
    fprintf('Comparing\n  reference: %s\n  candidate: %s\n', referenceFile, candidateFile)
    if isempty(differences)
        fprintf('No differences.\n')
        return
    end
    kinds = categorical(differences.Difference);
    fprintf('%d differences:\n', height(differences))
    summary = countcats(kinds);
    names = categories(kinds);
    for i = 1:numel(names)
        fprintf('  %-13s %d\n', names{i}, summary(i))
    end
    disp(differences)
end
