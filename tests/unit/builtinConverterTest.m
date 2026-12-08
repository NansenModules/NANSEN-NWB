classdef builtinConverterTest < matlab.unittest.TestCase
%builtinConverterTest - Tests for the converters that ship with the module
%
%   Tests the converters under nansen.module.nwb.conversion.builtin by
%   running each through the conversion runner and reading the result
%   back from the written file. Going through the runner rather than
%   calling the converters directly means the tests cover the contract
%   the converters are actually used under.
%
%   The ROI signal tests append to a file seeded with a plane
%   segmentation built directly in matnwb. The ROI mask test passes a
%   struct with the two properties of a NANSEN ROI group the converter
%   reads. TwoPhotonImageStack is not covered: it writes through NANSEN's
%   NWBExporter, which builds matnwb.types.core objects, a namespace the
%   matnwb 2.11 core does not define.
%
%   These tests need matnwb on the MATLAB path with generated core types.
%   They are filtered when it is unavailable.
%
%   See also: nansen.module.nwb.conversion.builtin.convertTimetableToTimeSeries

    properties (Access = private)
        OutputPath (1,1) string
    end

    methods (TestClassSetup)

        function addModuleToPath(testCase)
            testCase.applyFixture( ...
                matlab.unittest.fixtures.PathFixture(repositoryRoot()))
        end

        function assumeMatnwbIsAvailable(testCase)
            testCase.assumeNotEmpty(which("NwbFile"), ...
                "matnwb is not on the MATLAB path.")
            testCase.assumeNotEmpty(which("types.core.TimeSeries"), ...
                "matnwb core types have not been generated.")
        end
    end

    methods (TestMethodSetup)

        function useTemporaryOutputFile(testCase)
            fixture = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.OutputPath = fullfile(fixture.Folder, "test.nwb");
        end
    end

    methods (Test) % Timetable to TimeSeries

        function convertsEachTimetableVariableToItsOwnSeries(testCase)
            data = timetable(seconds((0:4)'), (1:5)', (6:10)', ...
                VariableNames=["speed", "pupil"]);

            nwbFile = testCase.convert(data, "TimetableTimeSeries");

            testCase.verifyEqual(sort(string(nwbFile.acquisition.keys())), ...
                ["pupil", "speed"])
        end

        function namesASingleSeriesAfterTheConfiguredName(testCase)
            data = timetable(seconds((0:4)'), (1:5)', VariableNames="speed");

            nwbFile = testCase.convert(data, "TimetableTimeSeries", ...
                NWBVariableName="RunningSpeed");

            testCase.verifyTrue(nwbFile.acquisition.isKey("RunningSpeed"))
        end

        function rejectsDataThatIsNotATimetable(testCase)
            testCase.verifyError( ...
                @() testCase.convert(magic(4), "TimetableTimeSeries"), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Test) % Timetable to TimeIntervals

        function convertsATimetableToIntervalsWithAStopTimeVariable(testCase)
            data = timetable(seconds([0; 10; 20]), seconds([5; 15; 25]), ...
                VariableNames="stopTime");

            nwbFile = testCase.convert(data, "TimetableTimeIntervals", ...
                NWBVariableName="epochs", PrimaryGroup="Intervals", ...
                ConverterArgs=struct("StopTimeVariable", "stopTime"));

            intervals = intervalsNamed(nwbFile, "epochs");
            testCase.verifyEqual(loadData(intervals.start_time)', [0 10 20])
            testCase.verifyEqual(loadData(intervals.stop_time)', [5 15 25])
        end

        function derivesStopTimesFromDurations(testCase)
            data = timetable(seconds([0; 10]), seconds([4; 6]), ...
                VariableNames="trialDuration");

            nwbFile = testCase.convert(data, "TimetableTimeIntervals", ...
                NWBVariableName="epochs", PrimaryGroup="Intervals", ...
                ConverterArgs=struct("DurationVariable", "trialDuration"));

            intervals = intervalsNamed(nwbFile, "epochs");
            testCase.verifyEqual(loadData(intervals.stop_time)', [4 16])
        end

        function runsEachIntervalToTheNextWhenNothingElseBoundsIt(testCase)
            % The last row has no successor, so nothing says when it ends
            % and it is dropped rather than given an invented stop time.
            data = timetable(seconds([0; 10; 20]), (1:3)', VariableNames="value");

            nwbFile = testCase.convert(data, "TimetableTimeIntervals", ...
                NWBVariableName="epochs", PrimaryGroup="Intervals");

            intervals = intervalsNamed(nwbFile, "epochs");
            testCase.verifyEqual(loadData(intervals.start_time)', [0 10])
            testCase.verifyEqual(loadData(intervals.stop_time)', [10 20])
        end

        function carriesTheOtherVariablesIntoColumns(testCase)
            data = timetable(seconds([0; 10]), seconds([5; 15]), ...
                ["go"; "nogo"], [1; 0], ...
                VariableNames=["stopTime", "trialType", "correct"]);

            nwbFile = testCase.convert(data, "TimetableTimeIntervals", ...
                NWBVariableName="epochs", PrimaryGroup="Intervals", ...
                ConverterArgs=struct("StopTimeVariable", "stopTime"));

            intervals = intervalsNamed(nwbFile, "epochs");
            testCase.verifyEqual(string(loadData(intervals.vectordata.get("trialType")))', ...
                ["go", "nogo"])
            testCase.verifyEqual(loadData(intervals.vectordata.get("correct"))', [1 0])
        end

        function describesColumnsByTheTimetableDescriptions(testCase)
            data = timetable(seconds([0; 10]), seconds([5; 15]), ...
                ["go"; "nogo"], [1; 0], ...
                VariableNames=["stopTime", "trialType", "correct"]);
            data.Properties.VariableDescriptions = ["", "Cue shown", ""];

            nwbFile = testCase.convert(data, "TimetableTimeIntervals", ...
                NWBVariableName="epochs", PrimaryGroup="Intervals", ...
                ConverterArgs=struct("StopTimeVariable", "stopTime"));

            intervals = intervalsNamed(nwbFile, "epochs");
            testCase.verifyEqual(string(intervals.vectordata.get("trialType").description), ...
                "Cue shown")
            testCase.verifyEqual(string(intervals.vectordata.get("correct").description), ...
                "Column correct")
        end

        function measuresDatetimesFromTheSessionStart(testCase)
            % NWB measures every time from session_start_time, and the
            % starts and stops of one table must share that origin.
            sessionStart = datetime(2026, 5, 10, TimeZone="UTC");
            data = timetable(sessionStart + seconds([10; 20]), ...
                sessionStart + seconds([15; 25]), VariableNames="stopTime");

            nwbFile = testCase.convert(data, "TimetableTimeIntervals", ...
                NWBVariableName="epochs", PrimaryGroup="Intervals", ...
                ConverterArgs=struct("StopTimeVariable", "stopTime"));

            intervals = intervalsNamed(nwbFile, "epochs");
            testCase.verifyEqual(loadData(intervals.start_time)', [10 20])
            testCase.verifyEqual(loadData(intervals.stop_time)', [15 25])
        end

        function rejectsAStopTimeVariableThatIsNotThere(testCase)
            data = timetable(seconds([0; 10]), (1:2)', VariableNames="value");

            testCase.verifyError( ...
                @() testCase.convert(data, "TimetableTimeIntervals", ...
                    PrimaryGroup="Intervals", ...
                    ConverterArgs=struct("StopTimeVariable", "noSuchVariable")), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Test) % Projection images

        function storesEachProjectionUnderItsOwnName(testCase)
            data = struct("average", magic(8), "maximum", magic(8) * 2);

            nwbFile = testCase.convert(data, "ProjectionImages", ...
                PrimaryGroup="Processing", NWBModule="ophys");

            testCase.verifyEqual(sort(imageNames(nwbFile)), ["average", "maximum"])
        end

        function storesASingleImageUnderTheConfiguredName(testCase)
            nwbFile = testCase.convert(magic(8), "ProjectionImages", ...
                NWBVariableName="AverageProjection", ...
                PrimaryGroup="Processing", NWBModule="ophys");

            testCase.verifyEqual(imageNames(nwbFile), "AverageProjection")
        end

        function rejectsDataThatIsNotAnImage(testCase)
            testCase.verifyError( ...
                @() testCase.convert("not an image", "ProjectionImages", ...
                    PrimaryGroup="Processing", NWBModule="ophys"), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Test) % Field potential sweeps

        function storesEachSweepOfTheChannelAsAnElectricalSeries(testCase)
            recording = patchClampRecording(["mV", "mV"], 2);
            recording.ChannelNames = ["IN 0", "IN 2"];

            nwbFile = testCase.convert(recording, "FieldPotentialSweeps", NWBVariableName="Field", ...
                ConverterArgs=struct("ChannelName", "IN 2", ...
                    "DeviceMetadata", struct("name", "EXT-10F"), ...
                    "ElectrodeGroupMetadata", struct("name", "field", "location", "CA1")));

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), ...
                ["Field_sweep001", "Field_sweep002"])
            series = nwbFile.acquisition.get("Field_sweep002");
            testCase.verifyClass(series, "types.core.ElectricalSeries")
            testCase.verifyEqual(series.data_conversion, 1e-3)
            testCase.verifyTrue(nwbFile.general_devices.isKey("EXT-10F"))
            testCase.verifyTrue(nwbFile.general_extracellular_ephys.isKey("field"))
        end

        function storesASingleSweepUnderTheItemName(testCase)
            recording = patchClampRecording("mV", 1);

            nwbFile = testCase.convert(recording, "FieldPotentialSweeps", NWBVariableName="Field", ...
                ConverterArgs=struct("ChannelIndex", 1, ...
                    "ElectrodeGroupMetadata", struct("location", "CA1")));

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), "Field")
        end

        function namesSweepsByTheFormatAndFirstNumber(testCase)
            recording = patchClampRecording("mV", 2);

            nwbFile = testCase.convert(recording, "FieldPotentialSweeps", NWBVariableName="Field", ...
                ConverterArgs=struct("ChannelIndex", "1", ...
                    "SweepNameFormat", "FieldRecordingSweep%04d", "FirstSweepNumber", 0, ...
                    "ElectrodeGroupMetadata", struct("location", "CA1")));

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), ...
                ["FieldRecordingSweep0000", "FieldRecordingSweep0001"])
        end

        function shiftsSweepsByTheStartTimeOffset(testCase)
            recording = patchClampRecording("mV", 2);

            nwbFile = testCase.convert(recording, "FieldPotentialSweeps", NWBVariableName="Field", ...
                ConverterArgs=struct("ChannelIndex", 1, "StartTimeOffset", 100, ...
                    "ElectrodeGroupMetadata", struct("location", "CA1")));

            % 40 samples at 1000 Hz: the second sweep starts 0.04 s after the first
            testCase.verifyEqual(nwbFile.acquisition.get("Field_sweep002").starting_time, ...
                100.04, AbsTol=1e-9)
        end

        function rejectsAChannelThatIsNotAVoltage(testCase)
            testCase.verifyError( ...
                @() testCase.convert(patchClampRecording("pA", 1), "FieldPotentialSweeps", ...
                    ConverterArgs=struct("ChannelIndex", 1, ...
                        "ElectrodeGroupMetadata", struct("location", "CA1"))), ...
                "nansen:nwb:converterFailed")
        end

        function rejectsAnItemThatNamesNoChannel(testCase)
            testCase.verifyError( ...
                @() testCase.convert(patchClampRecording("mV", 1), "FieldPotentialSweeps", ...
                    ConverterArgs=struct("ElectrodeGroupMetadata", struct("location", "CA1"))), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Test) % Patch-clamp sweeps

        function storesEachSweepAsItsOwnCurrentClampSeries(testCase)
            recording = patchClampRecording("mV", 3);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="Vm", ...
                ConverterArgs=struct("DeviceMetadata", struct("name", "EPC8"), ...
                    "ElectrodeMetadata", struct("name", "pipette", "location", "CA1")));

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), ...
                ["Vm_sweep001", "Vm_sweep002", "Vm_sweep003"])
            series = nwbFile.acquisition.get("Vm_sweep002");
            testCase.verifyClass(series, "types.core.CurrentClampSeries")
            testCase.verifyEqual(series.data_conversion, 1e-3)
            testCase.verifyEqual(string(series.data_unit), "volts")
            testCase.verifyEqual(series.sweep_number, uint32(2))
            testCase.verifyEqual(series.starting_time_rate, 1000)
            testCase.verifyTrue(nwbFile.general_devices.isKey("EPC8"))
            testCase.verifyTrue(nwbFile.general_intracellular_ephys.isKey("pipette"))
        end

        function storesACurrentChannelAsVoltageClampSeries(testCase)
            recording = patchClampRecording("pA", 2);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="Im");

            series = nwbFile.acquisition.get("Im_sweep001");
            testCase.verifyClass(series, "types.core.VoltageClampSeries")
            testCase.verifyEqual(series.data_conversion, 1e-12)
        end

        function ignoresComputedFieldsInTheItemMetadata(testCase)
            % The configurator's PatchClampSeries template holds
            % data_conversion = 1 and an empty electrode.
            metadata = struct("data_conversion", 1, "electrode", '', ...
                "gain", [], "description", "steps");

            nwbFile = testCase.verifyWarning( ...
                @() testCase.convert(patchClampRecording("mV", 1), "PatchClampSweeps", ...
                    NWBVariableName="Vm", Metadata=metadata), ...
                "nansen:nwb:metadataIgnored");

            series = nwbFile.acquisition.get("Vm_sweep001");
            testCase.verifyEqual(series.data_conversion, 1e-3)
            testCase.verifyEqual(string(series.description), "steps")
            testCase.verifyClass(series.electrode, "types.untyped.SoftLink")
        end

        function storesTheInjectedCurrentAsTheStimulusInCurrentClamp(testCase)
            % A current-clamp file also records the current monitor.
            recording = patchClampRecording(["mV", "pA"], 1);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell");

            testCase.verifyClass(nwbFile.acquisition.get("cell_ch1_sweep001"), ...
                "types.core.CurrentClampSeries")
            testCase.verifyFalse(nwbFile.acquisition.isKey("cell_ch2_sweep001"))
            testCase.verifyClass(nwbFile.stimulus_presentation.get("cell_ch2_sweep001"), ...
                "types.core.CurrentClampStimulusSeries")
        end

        function followsTheClampModeTheItemNames(testCase)
            recording = patchClampRecording(["mV", "pA"], 1);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell", ...
                ConverterArgs=struct("ClampMode", "voltage"));

            testCase.verifyClass(nwbFile.acquisition.get("cell_ch2_sweep001"), ...
                "types.core.VoltageClampSeries")
            testCase.verifyClass(nwbFile.stimulus_presentation.get("cell_ch1_sweep001"), ...
                "types.core.VoltageClampStimulusSeries")
        end

        function startsEachSweepAtItsRecordedTime(testCase)
            % abfload gives the sweep starts in samples of one channel.
            recording = patchClampRecording("mV", 3);
            recording.Header = struct("sweepStartInPts", [0; 5000; 10000]);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="Vm");

            startTimes = arrayfun(@(sweep) nwbFile.acquisition.get( ...
                sprintf("Vm_sweep%03d", sweep)).starting_time, 1:3);
            testCase.verifyEqual(startTimes, [0, 5, 10])
        end

        function rejectsAnUnknownClampMode(testCase)
            testCase.verifyError( ...
                @() testCase.convert(patchClampRecording("mV", 1), "PatchClampSweeps", ...
                    ConverterArgs=struct("ClampMode", "whole-cell")), ...
                "nansen:nwb:converterFailed")
        end

        function startsEverySweepAtZeroWithoutRecordedTimes(testCase)
            nwbFile = testCase.convert(patchClampRecording("mV", 2), "PatchClampSweeps", ...
                NWBVariableName="Vm");

            series = nwbFile.acquisition.get("Vm_sweep002");
            testCase.verifyEqual(series.starting_time, 0)
            testCase.verifySubstring(string(series.comments), "not recorded")
        end

        function warnsWhenRecordedStartsDoNotMatchTheSweeps(testCase)
            % Saying the file records no start times would be false here.
            recording = patchClampRecording("mV", 3);
            recording.Header = struct("sweepStartInPts", [0; 5000]);

            nwbFile = testCase.verifyWarning( ...
                @() testCase.convert(recording, "PatchClampSweeps", NWBVariableName="Vm"), ...
                "nansen:nwb:sweepStartTimesMismatch");

            series = nwbFile.acquisition.get("Vm_sweep003");
            testCase.verifyEqual(series.starting_time, 0)
            testCase.verifySubstring(string(series.comments), "do not match")
        end

        function storesASingleSweepGivenAsAMatrix(testCase)
            recording = patchClampRecording("mV", 1);
            recording.Data = (1:40)';

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="Vm");

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), "Vm_sweep001")
        end

        function storesOnlyTheChannelsTheItemSelects(testCase)
            recording = patchClampRecording(["mV", "pA"], 1);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell", ...
                ConverterArgs=struct("ChannelIndex", 2));

            % The first channel stored is a current, so this is voltage clamp.
            testCase.verifyEqual(string(nwbFile.acquisition.keys()), "cell_ch2_sweep001")
            testCase.verifyClass(nwbFile.acquisition.get("cell_ch2_sweep001"), ...
                "types.core.VoltageClampSeries")
            testCase.verifyEqual(nwbFile.stimulus_presentation.Count, uint64(0))
        end

        function takesVoltageClampWhenTheFirstChannelIsACurrent(testCase)
            recording = patchClampRecording(["pA", "mV"], 1);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell");

            testCase.verifyClass(nwbFile.acquisition.get("cell_ch1_sweep001"), ...
                "types.core.VoltageClampSeries")
            testCase.verifyClass(nwbFile.stimulus_presentation.get("cell_ch2_sweep001"), ...
                "types.core.VoltageClampStimulusSeries")
        end

        function namesChannelsThatShareANameByNumber(testCase)
            % Two series with one name would leave only the second.
            recording = patchClampRecording(["mV", "mV"], 1);
            recording.ChannelNames = ["IN 0", "IN 0"];

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell");

            testCase.verifyEqual(sort(string(nwbFile.acquisition.keys())), ...
                ["cell_ch1_sweep001", "cell_ch2_sweep001"])
        end

        function namesChannelsByTheirOwnNames(testCase)
            recording = patchClampRecording(["mV", "pA"], 1);
            recording.ChannelNames = ["Vm", "Im"];

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell");

            testCase.verifyTrue(nwbFile.acquisition.isKey("cell_Vm_sweep001"))
            testCase.verifyTrue(nwbFile.stimulus_presentation.isKey("cell_Im_sweep001"))
        end

        function writesTheStimulusDescriptionAndTheItemsComments(testCase)
            nwbFile = testCase.convert(patchClampRecording("mV", 1), "PatchClampSweeps", ...
                NWBVariableName="Vm", Metadata=struct("comments", "cell 1"), ...
                ConverterArgs=struct("StimulusDescription", "current steps"));

            series = nwbFile.acquisition.get("Vm_sweep001");
            testCase.verifyEqual(string(series.stimulus_description), "current steps")
            testCase.verifySubstring(string(series.comments), "cell 1")
            testCase.verifySubstring(string(series.comments), "not recorded")
        end

        function reusesTheDeviceAndElectrodeAcrossItems(testCase)
            converterArgs = struct("DeviceMetadata", struct("name", "EPC8"), ...
                "ElectrodeMetadata", struct("name", "pipette"));
            items = [ ...
                nansen.module.nwb.config.NWBDataItemConfig(VariableName="Vm", ...
                    NWBVariableName="Vm", ConverterName="PatchClampSweeps", ...
                    ConverterArgs=converterArgs), ...
                nansen.module.nwb.config.NWBDataItemConfig(VariableName="Vm2", ...
                    NWBVariableName="Vm2", ConverterName="PatchClampSweeps", ...
                    ConverterArgs=converterArgs)];
            config = nansen.module.nwb.config.NWBFileConfiguration( ...
                OutputPath=testCase.OutputPath, ...
                SessionMetadata=struct("session_description", "builtin converter test", ...
                    "identifier", "builtin-test", ...
                    "session_start_time", datetime(2026, 5, 10, TimeZone="UTC")), ...
                DataItems=items);
            converter = nansen.module.nwb.conversion.NWBFileConverter(config, ...
                DataResolver=@(name) patchClampRecording("mV", 1));

            nwbFile = nwbRead(converter.convert());

            testCase.verifyEqual(nwbFile.general_devices.Count, uint64(1))
            testCase.verifyEqual(nwbFile.general_intracellular_ephys.Count, uint64(1))
            testCase.verifyEqual(nwbFile.acquisition.Count, uint64(2))
        end

        function addsEachSweepToTheIcephysTables(testCase)
            recording = patchClampRecording(["mV", "pA"], 3);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell", ...
                ConverterArgs=struct("StimulusType", "step"));

            recordings = nwbFile.general_intracellular_ephys_intracellular_recordings;
            testCase.verifyEqual(numel(loaded(recordings.id.data)), 3)
            simultaneous = nwbFile.general_intracellular_ephys_simultaneous_recordings;
            testCase.verifyEqual(numel(loaded(simultaneous.id.data)), 3)
            sequential = nwbFile.general_intracellular_ephys_sequential_recordings;
            testCase.verifyEqual(numel(loaded(sequential.id.data)), 1)
            testCase.verifyEqual(string(loaded(sequential.stimulus_type.data)), "step")
        end

        function groupsPairedElectrodesOfOneSweepAsSimultaneous(testCase)
            recording = patchClampRecording(["mV", "mV"], 2);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="pair", ...
                ConverterArgs=struct( ...
                    "ElectrodeMetadata", struct("name", {"soma", "axon"}), ...
                    "ElectrodeChannels", {{1, 2}}));

            testCase.verifyTrue(nwbFile.general_intracellular_ephys.isKey("soma"))
            testCase.verifyTrue(nwbFile.general_intracellular_ephys.isKey("axon"))
            recordings = nwbFile.general_intracellular_ephys_intracellular_recordings;
            testCase.verifyEqual(numel(loaded(recordings.id.data)), 4)
            simultaneous = nwbFile.general_intracellular_ephys_simultaneous_recordings;
            testCase.verifyEqual(double(loaded(simultaneous.recordings_index.data))', [2, 4])
        end

        function selectsChannelsByName(testCase)
            % Files of one project can record their channels in another order.
            recording = patchClampRecording(["mV", "mV", "pA"], 1);
            recording.ChannelNames = ["Field", "Vm", "Im"];

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell", ...
                ConverterArgs=struct("ChannelIndex", {{'Vm', 'Im'}}));

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), "cell_Vm_sweep001")
            testCase.verifyTrue(nwbFile.stimulus_presentation.isKey("cell_Im_sweep001"))
        end

        function rejectsAChannelNameTheRecordingDoesNotHave(testCase)
            recording = patchClampRecording("mV", 1);
            recording.ChannelNames = "Vm";

            testCase.verifyError( ...
                @() testCase.convert(recording, "PatchClampSweeps", NWBVariableName="cell", ...
                    ConverterArgs=struct("ChannelIndex", "Im")), ...
                "nansen:nwb:invalidConverterArg")
        end

        function assignsPairedElectrodesByChannelName(testCase)
            recording = patchClampRecording(["mV", "mV"], 1);
            recording.ChannelNames = ["Vaxon", "Vsoma"];

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="pair", ...
                ConverterArgs=struct( ...
                    "ElectrodeMetadata", struct("name", {"soma", "axon"}), ...
                    "ElectrodeChannels", {{{'Vsoma'}, {'Vaxon'}}}));

            somaSeries = nwbFile.acquisition.get("pair_Vsoma_sweep001");
            testCase.verifySameHandle(somaSeries.electrode.target, ...
                nwbFile.general_intracellular_ephys.get("soma"))
        end

        function numbersSweepsFromTheFirstSweepNumber(testCase)
            nwbFile = testCase.convert(patchClampRecording("mV", 2), "PatchClampSweeps", ...
                NWBVariableName="Vm", ConverterArgs=struct("FirstSweepNumber", 0));

            testCase.verifyEqual(sort(string(nwbFile.acquisition.keys())), ...
                ["Vm_sweep000", "Vm_sweep001"])
            testCase.verifyEqual(nwbFile.acquisition.get("Vm_sweep000").sweep_number, uint32(0))
        end

        function numbersSweepsOnAcrossTheFilesOfARecording(testCase)
            first = patchClampRecording("mV", 2);
            first.StartTime = datetime(2026, 5, 10, 0, 0, 10);
            second = patchClampRecording("mV", 1);
            second.StartTime = datetime(2026, 5, 10, 0, 1, 0);

            nwbFile = testCase.convert([first, second], "PatchClampSweeps", NWBVariableName="Vm");

            testCase.verifyEqual(string(nwbFile.acquisition.keys()), ...
                ["Vm_sweep001", "Vm_sweep002", "Vm_sweep003"])
            third = nwbFile.acquisition.get("Vm_sweep003");
            testCase.verifyEqual(third.sweep_number, uint32(3))
            testCase.verifyEqual(third.starting_time, 60, AbsTol=1e-9)
            testCase.verifyEqual(nwbFile.acquisition.get("Vm_sweep001").starting_time, 10, AbsTol=1e-9)
        end

        function keepsRecordingTimesWhenAlignmentIsOff(testCase)
            recording = patchClampRecording("mV", 1);
            recording.StartTime = datetime(2026, 5, 10, 0, 0, 10);

            nwbFile = testCase.convert(recording, "PatchClampSweeps", NWBVariableName="Vm", ...
                ConverterArgs=struct("AlignToStartTime", false));

            testCase.verifyEqual(nwbFile.acquisition.get("Vm_sweep001").starting_time, 0)
        end

        function leavesTheIcephysTablesOutWhenTheItemSaysSo(testCase)
            nwbFile = testCase.convert(patchClampRecording("mV", 2), "PatchClampSweeps", ...
                NWBVariableName="Vm", ConverterArgs=struct("IcephysTables", false));

            testCase.verifyEmpty(nwbFile.general_intracellular_ephys_intracellular_recordings)
        end

        function rejectsDataThatIsNotARecording(testCase)
            testCase.verifyError( ...
                @() testCase.convert(struct("Data", []), "PatchClampSweeps"), ...
                "nansen:nwb:converterFailed")
        end

        function rejectsAChannelInAUnitThatIsNeitherVoltageNorCurrent(testCase)
            testCase.verifyError( ...
                @() testCase.convert(patchClampRecording("degC", 1), "PatchClampSweeps"), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Test) % ROI masks

        function convertsRoiMasksIntoAPlaneSegmentation(testCase)
            % The imaging plane and optical channel the converter creates
            % need NWB's required fields.
            nwbFile = testCase.convert(roiGroupStandIn(), "RoiGroupPlaneSegmentation", ...
                ConverterArgs=struct( ...
                    "ImagingPlaneMetadata", struct("excitation_lambda", 920, ...
                        "indicator", "GCaMP6s", "location", "V1"), ...
                    "OpticalChannelMetadata", struct("description", "green", ...
                        "emission_lambda", 525)));

            planeSegmentation = nwbFile.processing.get("ophys").nwbdatainterface ...
                .get("ImageSegmentation").planesegmentation.get("PlaneSegmentation");
            testCase.verifyNumElements(loadData(planeSegmentation.id), 2)
            testCase.verifyTrue(nwbFile.general_optophysiology.Count > 0, ...
                "The imaging plane the segmentation links to should be in the file.")
        end

        function namesTheImagingPlanePropertiesNwbRequires(testCase)
            % matnwb checks them only at export, after every item ran, and
            % its error names neither the item nor the argument to set.
            converterArgs = struct("ImagingPlaneMetadata", struct("location", "V1"), ...
                "OpticalChannelMetadata", struct("description", "green", ...
                    "emission_lambda", 525));

            try
                testCase.convert(roiGroupStandIn(), "RoiGroupPlaneSegmentation", ...
                    ConverterArgs=converterArgs);
                testCase.verifyFail("A plane without an indicator should be rejected.")
            catch exception
                testCase.verifyEqual(string(exception.identifier), "nansen:nwb:converterFailed")
                cause = exception.cause{1};
                testCase.verifyEqual(string(cause.identifier), "nansen:nwb:missingRequiredMetadata")
                testCase.verifySubstring(cause.message, "excitation_lambda, indicator")
            end
            testCase.verifyFalse(isfile(testCase.OutputPath), ...
                "Nothing should have been written.")
        end
    end

    methods (Test) % ROI signals

        function convertsASamplesByRoisMatrixAtTheConfiguredRate(testCase)
            % NANSEN saves RoiSignals_* variables as samples by ROIs.
            numSamples = 50;
            numRois = 3;

            series = testCase.appendRoiSignals(rand(numSamples, numRois), ...
                struct("SamplingRate", 30), numRois);

            testCase.verifyEqual(series.starting_time_rate, 30)
            testCase.verifyEqual(size(loadData(series)), [numRois, numSamples])
        end

        function convertsATimetableAtItsOwnRate(testCase)
            numRois = 2;
            data = timetable(rand(20, 1), rand(20, 1), SampleRate=10);

            series = testCase.appendRoiSignals(data, struct(), numRois);

            testCase.verifyEqual(series.starting_time_rate, 10)
            testCase.verifyEqual(size(loadData(series)), [numRois, 20])
        end

        function rejectsAMatrixWithoutASamplingRate(testCase)
            testCase.verifyError( ...
                @() testCase.appendRoiSignals(rand(20, 2), struct(), 2), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Test) % The generic neurodata path

        function buildsTheNeurodataTypeNamedByTheDataItem(testCase)
            nwbFile = testCase.convert((1:10)', "GenericNeurodataType", ...
                NWBVariableName="Signal", ...
                TargetNWBType="TimeSeries", ...
                Metadata=struct("data_unit", "volts", ...
                    "starting_time", 0, "starting_time_rate", 30));

            testCase.verifyTrue(nwbFile.acquisition.isKey("Signal"))
            testCase.verifyEqual(string(nwbFile.acquisition.get("Signal").data_unit), ...
                "volts")
        end

        function storesEachVariableOfATimetableUnderItsOwnName(testCase)
            % The generic path returns one object per timetable variable;
            % each must keep its own name rather than the item's.
            data = timetable(seconds((0:4)'), (1:5)', (6:10)', ...
                VariableNames=["speed", "pupil"]);

            nwbFile = testCase.convert(data, "GenericNeurodataType", ...
                NWBVariableName="Signals", TargetNWBType="TimeSeries", ...
                Metadata=struct("data_unit", "n/a"));

            testCase.verifyEqual(sort(string(nwbFile.acquisition.keys())), ...
                ["pupil", "speed"])
        end

        function rejectsAnItemThatNamesNoTargetType(testCase)
            testCase.verifyError( ...
                @() testCase.convert((1:10)', "GenericNeurodataType"), ...
                "nansen:nwb:converterFailed")
        end
    end

    methods (Access = private)

        function nwbFile = convert(testCase, data, converterName, itemOptions)
            arguments
                testCase
                data
                converterName (1,1) string
                itemOptions.?nansen.module.nwb.config.NWBDataItemConfig
            end

            % Every argument goes through one cell array: MATLAB does not
            % accept a cell expansion after name=value arguments.
            itemArguments = [{"VariableName", "testVariable", ...
                "ConverterName", converterName}, namedargs2cell(itemOptions)];
            item = nansen.module.nwb.config.NWBDataItemConfig(itemArguments{:});

            config = nansen.module.nwb.config.NWBFileConfiguration( ...
                OutputPath=testCase.OutputPath, ...
                SessionMetadata=struct( ...
                    "session_description", "builtin converter test", ...
                    "identifier", "builtin-test", ...
                    "session_start_time", datetime(2026, 5, 10, TimeZone="UTC")), ...
                DataItems=item);

            converter = nansen.module.nwb.conversion.NWBFileConverter(config, ...
                DataResolver=@(name) data);
            nwbFile = nwbRead(converter.convert());
        end

        function series = appendRoiSignals(testCase, data, converterArgs, numRois)
            % A RoiResponseSeries indexes the rows of a plane segmentation,
            % which RoiSignals requires to be in the file already.
            seedFileWithPlaneSegmentation(testCase.OutputPath, numRois)

            item = nansen.module.nwb.config.NWBDataItemConfig( ...
                VariableName="RoiSignals_MeanF", ConverterName="RoiSignals", ...
                ConverterArgs=converterArgs);
            config = nansen.module.nwb.config.NWBFileConfiguration( ...
                OutputPath=testCase.OutputPath, WriteMode="append", ...
                DataItems=item);

            converter = nansen.module.nwb.conversion.NWBFileConverter(config, ...
                DataResolver=@(name) data);
            nwbFile = nwbRead(converter.convert());

            series = nwbFile.processing.get("ophys").nwbdatainterface ...
                .get("Fluorescence").roiresponseseries.get("RoiSignals_MeanF");
        end
    end
end

function value = loaded(value)
%loaded - The values of a dataset, whether in memory or still in the file
    if isa(value, 'types.untyped.DataStub')
        value = value.load();
    end
end

function recording = patchClampRecording(units, numSweeps)
%patchClampRecording - The struct the ABF adapter returns, with made-up sweeps

    units = string(units);
    recording = struct( ...
        "Data", cumsum(ones(40, numel(units), numSweeps), 1), ...
        "SamplingRate", 1000, ...
        "ChannelNames", "", ...
        "ChannelUnits", units, ...
        "Header", struct());
end

function roiGroup = roiGroupStandIn()
%roiGroupStandIn - A struct with the two ROI group properties convertRoiGroup reads

    roiGroup = struct("FovImageSize", [16, 16], ...
        "roiArray", struct( ...
            "coordinates", {[1, 1; 2, 2], [5, 5; 5, 6; 6, 6]}, ...
            "pixelweights", {[1; 1], [0.5; 1; 0.5]}));
end

function seedFileWithPlaneSegmentation(filePath, numRois)
%seedFileWithPlaneSegmentation - Write a file holding only an ROI table
%
%   The names are the defaults convertRoiSignals looks the table up by.
%   Argument names are char because matnwb constructors key constrained
%   sets, such as the imaging plane's optical channels, by them in a
%   containers.Map, which rejects string keys.

    nwbFile = NwbFile( ...
        'session_description', "builtin converter test", ...
        'identifier', "builtin-test", ...
        'session_start_time', datetime(2026, 5, 10, TimeZone="UTC"));

    device = types.core.Device();
    nwbFile.general_devices.set('Microscope', device);

    imagingPlane = types.core.ImagingPlane( ...
        'optical_channel', types.core.OpticalChannel( ...
            'description', 'green', 'emission_lambda', 525), ...
        'device', types.untyped.SoftLink(device), ...
        'excitation_lambda', 920, ...
        'indicator', 'GCaMP6s', ...
        'location', 'V1');
    nwbFile.general_optophysiology.set('ImagingPlane', imagingPlane);

    planeSegmentation = types.core.PlaneSegmentation( ...
        'colnames', {'image_mask'}, ...
        'description', "test ROIs", ...
        'imaging_plane', types.untyped.SoftLink(imagingPlane), ...
        'image_mask', types.hdmf_common.VectorData( ...
            'data', rand(8, 8, numRois) > 0.5, 'description', "ROI masks"), ...
        'id', types.hdmf_common.ElementIdentifiers('data', int64(0:numRois-1)'));

    imageSegmentation = types.core.ImageSegmentation();
    imageSegmentation.planesegmentation.set('PlaneSegmentation', planeSegmentation);

    ophysModule = types.core.ProcessingModule('description', "ophys");
    ophysModule.nwbdatainterface.set('ImageSegmentation', imageSegmentation);
    nwbFile.processing.set('ophys', ophysModule);

    nwbExport(nwbFile, filePath);
end

function names = imageNames(nwbFile)
%imageNames - Names in the projection image collection
%
%   NWB 2.9 renamed the Images collection's member property from image to
%   baseimage, and the module does not pin a matnwb version.

    collection = nwbFile.processing.get("ophys") ...
        .nwbdatainterface.get("FovProjectionImages");

    if isprop(collection, 'baseimage')
        names = sort(string(collection.baseimage.keys()));
    else
        names = sort(string(collection.image.keys()));
    end
end

function intervals = intervalsNamed(nwbFile, name)
%intervalsNamed - Read an interval table back, wherever NWB put it
%
%   NWB gives trials, epochs and invalid_times their own properties on
%   the file rather than keeping them in the general intervals set, and
%   matnwb routes a table with one of those names accordingly on export.

    canonicalProperty = "intervals_" + name;
    if isprop(nwbFile, canonicalProperty) && ~isempty(nwbFile.(canonicalProperty))
        intervals = nwbFile.(canonicalProperty);
        return
    end

    intervals = nwbFile.intervals.get(name);
end

function values = loadData(vectorData)
%loadData - Read a column's data whether or not it is a stub

    values = vectorData.data;
    if isa(values, "types.untyped.DataStub")
        values = values.load();
    end
end

function folderPath = repositoryRoot()
%repositoryRoot - Path of the repository holding this test

    folderPath = fileparts(fileparts(fileparts(mfilename("fullpath"))));
end
