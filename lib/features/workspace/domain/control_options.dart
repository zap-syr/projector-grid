/// Command choices the control bar offers as dropdowns and the Web API
/// accepts as actions (`web_actions.dart`), keyed by their NTCONTROL command.
/// One list for both, so the web can't offer or send something the app
/// doesn't.
library;

const Map<String, String> kInputOptions = {
  'IIS:HD1': 'HDMI 1',
  'IIS:HD2': 'HDMI 2',
  'IIS:DP1': 'DisplayPort',
  'IIS:DVI': 'DVI-D',
  'IIS:SD1': 'SDI 1',
  'IIS:SD2': 'SDI 2',
  'IIS:DL1': 'Digital Link',
  'IIS:RG1': 'Computer 1',
  'IIS:RG2': 'Computer 2',
  'IIS:VID': 'Video',
  'IIS:SVD': 'Y/C',
};

const Map<String, String> kLensCalibrationOptions = {
  'VXX:LNSI0=+00001': 'All',
  'VXX:LNSI0=+00011': 'Shift',
  'VXX:LNSI0=+00012': 'Focus',
  'VXX:LNSI0=+00013': 'Zoom',
  'VXX:LNSI0=+00021': 'Shift/Focus',
  'VXX:LNSI0=+00022': 'Shift/Zoom',
  'VXX:LNSI0=+00023': 'Focus/Zoom',
};
