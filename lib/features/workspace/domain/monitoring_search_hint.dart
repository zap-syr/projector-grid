/// The Monitoring search's placeholder when it has room for it.
const monitoringSearchHintLong = 'Search IP, model, serial';

/// The placeholder when the long one would be cut.
const monitoringSearchHintShort = 'Search';

/// The longer placeholder only when it fits the field's text room
/// ([textRoom], px), else the short one, so a placeholder is never ellipsized.
/// [longWidth] is the long one's width in the style it is drawn with.
String monitoringSearchHint({
  required double textRoom,
  required double longWidth,
}) => longWidth <= textRoom
    ? monitoringSearchHintLong
    : monitoringSearchHintShort;
