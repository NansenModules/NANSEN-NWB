function rowIds = appendSimultaneousRecordings(nwbFile, rowGroups)
%appendSimultaneousRecordings - Group intracellular recordings made at the same time
%   rowIds = appendSimultaneousRecordings(nwbFile, rowGroups) adds one row
%   to the file's simultaneous recordings table per element of rowGroups,
%   a cell array of vectors of 0-based ids of intracellular recordings
%   table rows, such as the rows of the electrodes recorded in one sweep.
%   The table is created on first use. rowIds are the ids of the new rows.
%
%   See also appendIntracellularRecordings, appendSequentialRecording

    arguments
        nwbFile (1,1) NwbFile
        rowGroups cell
    end

    recordingsTable = nwbFile.general_intracellular_ephys_intracellular_recordings;
    if isempty(recordingsTable)
        error("nansen:nwb:noIntracellularRecordings", ...
            "The file has no intracellular recordings to group.")
    end

    [flatRows, endOffsets] = flatten(rowGroups);
    numGroups = numel(rowGroups);

    existing = nwbFile.general_intracellular_ephys_simultaneous_recordings;
    if isempty(existing)
        rowIds = int64(0:numGroups-1)';

        recordings = types.hdmf_common.DynamicTableRegion( ...
            'description', 'Rows of the intracellular recordings table recorded at the same time', ...
            'table', types.untyped.ObjectView(recordingsTable), ...
            'data', flatRows);
        recordingsIndex = types.hdmf_common.VectorIndex( ...
            'description', 'Index into the recordings column', ...
            'target', types.untyped.ObjectView(recordings), ...
            'data', endOffsets);

        nwbFile.general_intracellular_ephys_simultaneous_recordings = ...
            types.core.SimultaneousRecordingsTable( ...
                'colnames', {'recordings'}, ...
                'description', 'Groups of intracellular recordings made at the same time', ...
                'id', types.hdmf_common.ElementIdentifiers('data', rowIds), ...
                'recordings', recordings, ...
                'recordings_index', recordingsIndex);
    else
        numExisting = numel(existing.id.data);
        rowIds = int64(numExisting:(numExisting + numGroups - 1))';

        previousEnd = uint64(0);
        if ~isempty(existing.recordings_index.data)
            previousEnd = uint64(existing.recordings_index.data(end));
        end

        existing.id.data = [existing.id.data; rowIds];
        existing.recordings.data = [existing.recordings.data; flatRows];
        existing.recordings_index.data = [existing.recordings_index.data; endOffsets + previousEnd];
    end
end

function [flatRows, endOffsets] = flatten(rowGroups)
%flatten - Ragged groups as one column and its cumulative end offsets
    flatRows = zeros(0, 1, 'int64');
    endOffsets = zeros(numel(rowGroups), 1, 'uint64');
    for k = 1:numel(rowGroups)
        flatRows = [flatRows; int64(rowGroups{k}(:))]; %#ok<AGROW>
        endOffsets(k) = uint64(numel(flatRows));
    end
end
