/// Locates resource folders (public/, config/) independent of the working directory.
module d.diagram.infrastructure.configuration.paths;

import std.file : exists, isDir, thisExePath;
import std.path : buildNormalizedPath, dirName;

/// Returns the first existing directory named `name` near the cwd or the executable.
string resolveResourceDir(string name)
{
	string exeDir;
	try
		exeDir = thisExePath.dirName;
	catch (Exception)
		exeDir = ".";
	foreach (c; [name, buildNormalizedPath(exeDir, name), buildNormalizedPath(exeDir, "..", name),
			buildNormalizedPath(exeDir, "..", "..", name),
			buildNormalizedPath(exeDir, "..", "share", "diagramm", name), // e.g. /app/share/diagramm (Flatpak)
			"/usr/share/diagramm/" ~ name])
		if (c.exists && c.isDir)
			return c;
	return name;
}
