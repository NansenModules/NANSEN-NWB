function filePath = metadataInstanceFilePath(neuroDataType, extension)
%metadataInstanceFilePath - Where a neurodata type's stored instances live
%   filePath = metadataInstanceFilePath(neuroDataType) returns the path of
%   the JSON file holding a project's instances of the type, in the
%   project's metadata/nwb/instances folder.
%
%   filePath = metadataInstanceFilePath(neuroDataType, ".mat") returns the
%   path of the configurator's catalog file for the type instead.
%
%   See also nansen.module.nwb.internal.getMetadataCatalog

    arguments
        neuroDataType (1,1) string
        extension (1,1) string = ".json"
    end

    currentProject = nansen.getCurrentProject();
    folderPath = fullfile(currentProject.getMetadataFolder(), 'nwb', 'instances');
    fileName = strrep(neuroDataType, ".", "_") + extension;
    filePath = string(fullfile(folderPath, fileName));
end
