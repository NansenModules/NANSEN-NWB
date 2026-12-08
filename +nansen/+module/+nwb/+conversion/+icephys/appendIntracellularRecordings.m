function rowIds = appendIntracellularRecordings(nwbFile, electrode, stimulusSeries, responseSeries)
%appendIntracellularRecordings - Add rows to the file's intracellular recordings table
%   rowIds = appendIntracellularRecordings(nwbFile, electrode, stimulusSeries,
%   responseSeries) adds one row per element of responseSeries, a cell
%   array of patch-clamp series, linking it to the stimulus series in the
%   same element of stimulusSeries and to electrode. The table and its
%   electrodes, stimuli and responses sub-tables are created on first use.
%   rowIds are the 0-based ids of the new rows.
%
%   An element of stimulusSeries may be empty for a recording without a
%   stored stimulus. Its row then refers to no stimulus, written as the
%   schema prescribes: idx_start and count of -1.
%
%   Each row covers its whole series: idx_start 0 and count the number of
%   samples.
%
%   See also appendSimultaneousRecordings, appendSequentialRecording

    arguments
        nwbFile (1,1) NwbFile
        electrode (1,1) types.core.IntracellularElectrode
        stimulusSeries cell
        responseSeries cell
    end

    numRows = numel(responseSeries);
    if numel(stimulusSeries) ~= numRows
        error("nansen:nwb:invalidArgument", ...
            "There must be one stimulus element, possibly empty, per response.")
    end
    if numRows == 0
        rowIds = zeros(0, 1, 'int64');
        return
    end

    [stimulusRefs, stimulusStart, stimulusCount] = references(stimulusSeries, responseSeries);
    [responseRefs, responseStart, responseCount] = references(responseSeries, responseSeries);
    electrodeRefs = repmat(types.untyped.ObjectView(electrode), numRows, 1);

    existing = nwbFile.general_intracellular_ephys_intracellular_recordings;
    if isempty(existing)
        rowIds = int64(0:numRows-1)';

        % The description of these tables is fixed by the schema, and
        % matnwb refuses one passed explicitly.
        electrodesTable = types.core.IntracellularElectrodesTable( ...
            'colnames', {'electrode'}, ...
            'id', types.hdmf_common.ElementIdentifiers('data', rowIds), ...
            'electrode', types.hdmf_common.VectorData( ...
                'data', electrodeRefs, ...
                'description', 'Column for storing the reference to the intracellular electrode'));

        stimuliTable = types.core.IntracellularStimuliTable( ...
            'colnames', {'stimulus'}, ...
            'id', types.hdmf_common.ElementIdentifiers('data', rowIds), ...
            'stimulus', types.core.TimeSeriesReferenceVectorData( ...
                'description', 'Column storing the reference to the recorded stimulus for the recording (rows)', ...
                'data', struct('idx_start', stimulusStart, 'count', stimulusCount, ...
                    'timeseries', stimulusRefs)));

        responsesTable = types.core.IntracellularResponsesTable( ...
            'colnames', {'response'}, ...
            'id', types.hdmf_common.ElementIdentifiers('data', rowIds), ...
            'response', types.core.TimeSeriesReferenceVectorData( ...
                'description', 'Column storing the reference to the recorded response for the recording (rows)', ...
                'data', struct('idx_start', responseStart, 'count', responseCount, ...
                    'timeseries', responseRefs)));

        recordingsTable = types.core.IntracellularRecordingsTable( ...
            'categories', {'electrodes', 'stimuli', 'responses'}, ...
            'id', types.hdmf_common.ElementIdentifiers('data', rowIds));
        recordingsTable.electrodes = electrodesTable;
        recordingsTable.stimuli = stimuliTable;
        recordingsTable.responses = responsesTable;

        nwbFile.general_intracellular_ephys_intracellular_recordings = recordingsTable;
    else
        numExisting = numel(existing.id.data);
        rowIds = int64(numExisting:(numExisting + numRows - 1))';

        existing.electrodes.id.data = [existing.electrodes.id.data; rowIds];
        existing.electrodes.electrode.data = [existing.electrodes.electrode.data; electrodeRefs];

        existing.stimuli.id.data = [existing.stimuli.id.data; rowIds];
        existing.stimuli.stimulus.data = appendReferences(existing.stimuli.stimulus.data, ...
            stimulusStart, stimulusCount, stimulusRefs);

        existing.responses.id.data = [existing.responses.id.data; rowIds];
        existing.responses.response.data = appendReferences(existing.responses.response.data, ...
            responseStart, responseCount, responseRefs);

        existing.id.data = [existing.id.data; rowIds];
    end
end

function [refs, starts, counts] = references(series, fallbackSeries)
%references - Object views, start indices and counts of a row's series
%
%   A missing series is written as idx_start = count = -1, still pointing
%   at a series of the file, here the row's response, as the schema
%   requires the reference to be valid.

    numRows = numel(series);
    starts = zeros(1, numRows);
    counts = zeros(1, numRows);
    refs = types.untyped.ObjectView.empty(1, 0);
    for i = 1:numRows
        if isempty(series{i})
            refs(i) = types.untyped.ObjectView(fallbackSeries{i});
            starts(i) = -1;
            counts(i) = -1;
        else
            refs(i) = types.untyped.ObjectView(series{i});
            counts(i) = numel(series{i}.data);
        end
    end
end

function combined = appendReferences(oldData, starts, counts, refs)
%appendReferences - Append to a TimeSeriesReferenceVectorData payload
%
%   matnwb holds the payload as a struct of parallel row vectors.

    combined = struct( ...
        'idx_start', [oldData.idx_start, starts], ...
        'count', [oldData.count, counts], ...
        'timeseries', [oldData.timeseries, refs]);
end
