function rowId = appendSequentialRecording(nwbFile, simultaneousRowIds, stimulusType)
%appendSequentialRecording - Group simultaneous recordings into one protocol run
%   rowId = appendSequentialRecording(nwbFile, simultaneousRowIds, stimulusType)
%   adds one row to the file's sequential recordings table, holding the
%   simultaneous recordings table rows simultaneousRowIds, typically the
%   sweeps of one protocol, and the text stimulusType. The table is
%   created on first use. rowId is the id of the new row.
%
%   See also appendIntracellularRecordings, appendSimultaneousRecordings

    arguments
        nwbFile (1,1) NwbFile
        simultaneousRowIds {mustBeInteger}
        stimulusType (1,1) string
    end

    simultaneousTable = nwbFile.general_intracellular_ephys_simultaneous_recordings;
    if isempty(simultaneousTable)
        error("nansen:nwb:noSimultaneousRecordings", ...
            "The file has no simultaneous recordings to group.")
    end

    flatRows = int64(simultaneousRowIds(:));
    existing = nwbFile.general_intracellular_ephys_sequential_recordings;

    if isempty(existing)
        rowId = int64(0);
        simultaneousRecordings = types.hdmf_common.DynamicTableRegion( ...
            'description', 'A reference to one or more rows of the simultaneous recordings table', ...
            'table', types.untyped.ObjectView(simultaneousTable), ...
            'data', flatRows);
        simultaneousIndex = types.hdmf_common.VectorIndex( ...
            'description', 'Index for the simultaneous_recordings column', ...
            'target', types.untyped.ObjectView(simultaneousRecordings), ...
            'data', uint64(numel(flatRows)));

        nwbFile.general_intracellular_ephys_sequential_recordings = ...
            types.core.SequentialRecordingsTable( ...
                'colnames', {'simultaneous_recordings', 'stimulus_type'}, ...
                'id', types.hdmf_common.ElementIdentifiers('data', rowId), ...
                'simultaneous_recordings', simultaneousRecordings, ...
                'simultaneous_recordings_index', simultaneousIndex, ...
                'stimulus_type', types.hdmf_common.VectorData( ...
                    'data', {char(stimulusType)}, ...
                    'description', 'The type of stimulus used for the sequential recording'));
    else
        rowId = int64(numel(existing.id.data));
        previousEnd = uint64(numel(existing.simultaneous_recordings.data));

        existing.id.data = [existing.id.data; rowId];
        existing.simultaneous_recordings.data = [existing.simultaneous_recordings.data; flatRows];
        existing.simultaneous_recordings_index.data = ...
            [existing.simultaneous_recordings_index.data; previousEnd + uint64(numel(flatRows))];
        existing.stimulus_type.data = [existing.stimulus_type.data; {char(stimulusType)}];
    end
end
