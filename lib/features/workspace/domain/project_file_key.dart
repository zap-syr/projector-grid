/// [path] as a key that is the same for every spelling of one project file:
/// the file systems of Windows and macOS ignore case, and the save dialog
/// returns a name as it was typed.
String projectFileKey(String path) => path.toLowerCase();
