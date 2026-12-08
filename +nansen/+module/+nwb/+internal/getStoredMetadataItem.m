function item = getStoredMetadataItem(neuroDataType, instanceName)
%getStoredMetadataItem - Get a stored metadata instance by name
%   item = getStoredMetadataItem(neuroDataType, instanceName) returns the
%   instance of the given neurodata type stored under instanceName in the
%   project's metadata, or an empty struct when there is none.
%
%   Instances are looked up in two places, in this order:
%
%     1. The metadata catalog the NWB configurator saves to,
%        metadata/nwb/instances/<type>.mat.
%     2. A JSON file next to it, metadata/nwb/instances/<type>.json, with
%        <type> spelled as in the catalog's file name, e.g.
%        types_core_Device.json. It holds a list of instances, each an
%        object with a "name":
%
%            [ {"name": "Probe", "description": "A tetrode drive"} ]
%
%        A dynamic table such as the electrodes table lists its rows
%        under "DynamicTable", one object per row:
%
%            [ {"name": "ElectrodesTable",
%               "DynamicTable": [ {"location": "CA1", "group_name": "Tetrode1"} ]} ]
%
%   The JSON file lets a project keep its recording setup as text under
%   version control, without making it by hand in the configurator.
%
%   See also nansen.module.nwb.internal.getMetadataCatalog,
%   nansen.module.nwb.internal.getMetadataInstance

    instanceName = string(instanceName);

    catalog = nansen.module.nwb.internal.getMetadataCatalog(neuroDataType);
    if any(string(catalog.ItemNames) == instanceName)
        item = catalog.get(char(instanceName));
        return
    end

    item = struct.empty;
    fileItems = nansen.module.nwb.internal.readMetadataInstanceFile(neuroDataType);
    for i = 1:numel(fileItems)
        if string(fileItems{i}.name) == instanceName
            item = fileItems{i};
            return
        end
    end

    error("nansen:nwb:missingMetadataInstance", ...
        ['No %s named ''%s'' is stored in the project''s NWB metadata. ', ...
         'Create it in the NWB configurator, or add it to %s.'], ...
        neuroDataType, instanceName, ...
        nansen.module.nwb.internal.metadataInstanceFilePath(neuroDataType))
end
