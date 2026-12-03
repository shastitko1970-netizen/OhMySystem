/// IslandBot has one native window. Keep translated UI labels separate from
/// the user's text, file names, clipboard contents and agent output.
bool english = false;
String tr(String ru, String en) => english ? en : ru;
