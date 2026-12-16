/// The Monitoring search's placeholder when it has room for it.
const monitoringSearchHintLong = 'Search IP, model, serial';

/// The placeholder when the long one would be cut.
const monitoringSearchHintShort = 'Search';

/// The longer placeholder only when it fits the field's text room
/// ([textRoom], px), else the short one, else none (empty): a placeholder is
/// never ellipsized. [longWidth] and [shortWidth] are their widths in the
/// style they are drawn with.
String monitoringSearchHint({
  required double textRoom,
  required double longWidth,
  required double shortWidth,
}) {
  if (longWidth <= textRoom) return monitoringSearchHintLong;
  if (shortWidth <= textRoom) return monitoringSearchHintShort;
  return '';
}
