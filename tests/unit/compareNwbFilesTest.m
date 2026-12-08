classdef compareNwbFilesTest < matlab.unittest.TestCase
%compareNwbFilesTest - Tests for compareNwbFiles
%
%   Tests nansen.module.nwb.file.compareNwbFiles on small HDF5 files
%   written with h5create and h5write, so that MatNWB is not needed. The
%   function walks the files as HDF5 and does not rely on NWB types.
%
%   See also: nansen.module.nwb.file.compareNwbFiles

    properties
        Folder (1,1) string
    end

    methods (TestClassSetup)

        function addModuleToPath(testCase)
            testCase.applyFixture( ...
                matlab.unittest.fixtures.PathFixture(repositoryRoot()))
        end
    end

    methods (TestMethodSetup)

        function createFolder(testCase)
            fixture = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.Folder = string(fixture.Folder);
        end
    end

    methods (Test)

        function identicalFilesHaveNoDifferences(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb");

            differences = compare(reference, candidate);

            testCase.verifyEmpty(differences)
        end

        function changedValueIsReported(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", Data=[1 2 4]);

            differences = compare(reference, candidate);

            testCase.verifyEqual(differences.Path, "/acquisition/series/data")
            testCase.verifyEqual(differences.Difference, "value")
        end

        function valueWithinToleranceIsAccepted(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", Data=[1 2 3+1e-9]);

            differences = compare(reference, candidate, AbsTol=1e-6);

            testCase.verifyEmpty(differences)
        end

        function changedSizeIsReported(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", Data=[1 2 3 4]);

            differences = compare(reference, candidate);

            testCase.verifyEqual(differences.Difference, "size")
        end

        function missingAndExtraDatasetsAreReported(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", DatasetName="renamed");

            differences = compare(reference, candidate);

            testCase.verifyEqual(sort(differences.Difference), ["extra"; "missing"])
            testCase.verifyEqual(sort(differences.Path), ...
                ["/acquisition/series/data"; "/acquisition/series/renamed"])
        end

        function changedAttributeIsReported(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", Unit="millivolts");

            differences = compare(reference, candidate);

            testCase.verifyEqual(differences.Path, "/acquisition/series/data@unit")
            testCase.verifyEqual(differences.Difference, "value")
        end

        function volatileValuesAreIgnoredByDefault(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", ...
                CreateDate="2030-01-01T00:00:00", ObjectId="another-id");

            differences = compare(reference, candidate);

            testCase.verifyEmpty(differences)
        end

        function emptyIgnorePatternComparesEverything(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", ObjectId="another-id");

            differences = compare(reference, candidate, IgnorePattern=string.empty);

            testCase.verifyEqual(differences.Path, "/acquisition/series@object_id")
        end

        function largeDatasetIsComparedBySizeOnly(testCase)
            reference = testCase.writeFile("reference.nwb");
            candidate = testCase.writeFile("candidate.nwb", Data=[1 2 4]);

            differences = compare(reference, candidate, MaxElements=2);

            testCase.verifyEqual(differences.Difference, "not compared")
        end
    end

    methods (Access = private)

        function filePath = writeFile(testCase, fileName, options)
        %writeFile Write a minimal file with the layout of an NWB file
            arguments
                testCase
                fileName (1,1) string
                options.Data (1,:) double = [1 2 3]
                options.DatasetName (1,1) string = "data"
                options.Unit (1,1) string = "volts"
                options.CreateDate (1,1) string = "2026-01-01T00:00:00"
                options.ObjectId (1,1) string = "a-fixed-id"
            end

            filePath = fullfile(testCase.Folder, fileName);
            datasetPath = "/acquisition/series/" + options.DatasetName;

            h5create(filePath, datasetPath, numel(options.Data))
            h5write(filePath, datasetPath, options.Data(:))
            h5writeatt(filePath, datasetPath, "unit", char(options.Unit))
            h5writeatt(filePath, "/acquisition/series", "object_id", char(options.ObjectId))

            h5create(filePath, "/session_number", 1)
            h5write(filePath, "/session_number", 7)

            % file_create_date is text in an NWB file; a number stands in
            % for it here, since only its path matters to the test
            h5create(filePath, "/file_create_date", 1)
            h5write(filePath, "/file_create_date", double(strlength(options.CreateDate)) + ...
                double(options.CreateDate ~= "2026-01-01T00:00:00"))
        end
    end
end

function differences = compare(reference, candidate, varargin)
    differences = nansen.module.nwb.file.compareNwbFiles(reference, candidate, varargin{:});
end

function folderPath = repositoryRoot()
%repositoryRoot - Path of the repository holding this test

    folderPath = fileparts(fileparts(fileparts(mfilename("fullpath"))));
end
