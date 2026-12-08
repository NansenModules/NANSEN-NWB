function instanceNames = getMetadataInstanceNames(neuroDataType)
%getMetadataInstanceNames - Get names of stored type instances
%
%   instanceNames = getMetadataInstanceNames(neuroDataType) returns the
%   names under which instances of the given neurodata type are stored in
%   the project's metadata catalog. Use getMetadataInstance to retrieve one
%   of them.
%
%   See also: nansen.module.nwb.internal.getMetadataInstance

    catalog = nansen.module.nwb.internal.getMetadataCatalog(neuroDataType);

    % Todo: Specify name property.
    instanceNames = catalog.ItemNames;

    % Instances kept as JSON are offered too, after the catalog's own.
    fileItems = nansen.module.nwb.internal.readMetadataInstanceFile(neuroDataType);
    if ~isempty(fileItems)
        fileNames = cellfun(@(item) char(item.name), fileItems, 'UniformOutput', false);
        catalogNames = cellstr(string(instanceNames));
        isNew = ~ismember(fileNames, catalogNames);
        instanceNames = [reshape(catalogNames, 1, []), reshape(fileNames(isNew), 1, [])];
    end
end
