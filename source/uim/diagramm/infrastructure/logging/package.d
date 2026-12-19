/// Technical logging setup.
module uim.diagramm.infrastructure.logging;

import vibe.core.log;

void configureLogging(string level)
{
	switch (level)
	{
	case "debug": setLogLevel(LogLevel.debug_); break;
	case "warn": setLogLevel(LogLevel.warn); break;
	case "error": setLogLevel(LogLevel.error); break;
	default: setLogLevel(LogLevel.info); break;
	}
	setLogFormat(FileLogger.Format.threadTime, FileLogger.Format.threadTime);
}
