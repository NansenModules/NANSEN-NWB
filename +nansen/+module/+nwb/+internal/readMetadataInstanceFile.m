function items = readMetadataInstanceFile(neuroDataType)
%readMetadataInstanceFile - Read a project's JSON instances of a neurodata type
%   items = readMetadataInstanceFile(neuroDataType) returns a cell array
%   with one struct per instance in the type's JSON file, or an empty
%   cell array when the project has no such file. A "DynamicTable" field
%   is returned as a MATLAB table, with text columns as strings.
%
%   See also nansen.module.nwb.internal.getStoredMetadataItem

    items = {};
    filePath = nansen.module.nwb.internal.metadataInstanceFilePath(neuroDataType);
    if ~isfile(filePath)
        return
    end

    try
        decoded = jsondecode(fileread(filePath));
    catch cause
        exception = MException("nansen:nwb:invalidConfigFile", ...
            'Could not read the NWB metadata instances ''%s'': the file is not valid JSON.', ...
            filePath);
        throw(addCause(exception, cause))
    end

    % jsondecode gives a struct array when all instances have the same
    % fields, and a cell array when they differ.
    if isstruct(decoded)
        items = num2cell(decoded(:));
    else
        items = decoded(:);
    end

    for i = 1:numel(items)
        if ~isstruct(items{i}) || ~isfield(items{i}, 'name')
            error("nansen:nwb:invalidMetadataInstances", ...
                'Every instance in ''%s'' must be an object with a "name".', filePath)
        end
        if isfield(items{i}, 'DynamicTable')
            items{i}.DynamicTable = rowsToTable(items{i}.DynamicTable);
        end
    end
end

function T = rowsToTable(rows)
%rowsToTable - Table rows given as JSON objects, as a MATLAB table

    if iscell(rows)
        rows = [rows{:}];
    end
    T = struct2table(rows(:), 'AsArray', true);
    for name = string(T.Properties.VariableNames)
        if iscellstr(T.(name))
            T.(name) = string(T.(name));
        end
    end
end
