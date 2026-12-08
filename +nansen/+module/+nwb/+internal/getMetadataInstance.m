function metadataStruct = getMetadataInstance(instanceName, nwbType)
%getMetadataInstance - Get nwb instance from catalog by name
%
%   Looks in the configurator's catalog, then the project's JSON
%   instances; see getStoredMetadataItem.
    
    if isempty(instanceName); metadataStruct = struct.empty; return; end

    metadataStruct = nansen.module.nwb.internal.getStoredMetadataItem(nwbType, instanceName);
    [metadataStruct, ~] = utility.struct.popfield(metadataStruct, 'Uuid', false);
end
