function offset = recordingStartOffset(recording, nwbFile, variableName)
%recordingStartOffset - Seconds from the session start to the start of a recording
%   offset = recordingStartOffset(recording, nwbFile, variableName) reads
%   the StartTime field of a recording struct.
%
%   A recording that carries a StartTime, as the ABF header adapter gives
%   it, is placed at that time on the session's timeline, which is how the
%   files of a multi-file item line up. Without one it starts at the
%   session start. A StartTime without a time zone is taken to be in the
%   zone of the session start time.

    offset = 0;
    if ~isfield(recording, "StartTime") || isempty(recording.StartTime) ...
            || ~isdatetime(recording.StartTime) || isnat(recording.StartTime)
        return
    end

    sessionStart = nwbFile.session_start_time;
    if iscell(sessionStart)
        sessionStart = sessionStart{1};
    end
    if ~isdatetime(sessionStart)
        sessionStart = nansen.module.nwb.internal.iso8601ToDatetime(string(sessionStart));
    end

    startTime = recording.StartTime;
    if isempty(startTime.TimeZone)
        startTime.TimeZone = sessionStart.TimeZone;
    end
    offset = seconds(startTime - sessionStart);
    if offset < 0
        error("nansen:nwb:recordingBeforeSessionStart", ...
            "A recording of '%s' starts %.3f s before the session start time.", ...
            variableName, -offset)
    end
end
