import '../constants/osmium_constants.dart';

/// USB HID keyboard usages (page 0x07) to Windows virtual keys and scan codes.
/// Shares the desktop client's mappings, with Command mapped to the Windows key.
class HidKeyMap {
  HidKeyMap._();

  static WinKeySpec? lookup(int usage) {
    if (usage >> 16 != 7) return null;
    final key = usage & 0xffff;
    if (key >= 0x04 && key <= 0x1d) {
      return WinKeys.byLabel[String.fromCharCode(0x41 + key - 0x04)];
    }
    if (key >= 0x1e && key <= 0x27) {
      return WinKeys.byLabel['1234567890'[key - 0x1e]];
    }
    return _keys[key];
  }

  static const Map<int, WinKeySpec> _keys = {
    0x28: WinKeys.enter,
    0x29: WinKeys.esc,
    0x2A: WinKeys.backspace,
    0x2B: WinKeys.tab,
    0x2C: WinKeys.space,
    0x2D: WinKeySpec(vk: 0xBD, scan: 0x0C), // -
    0x2E: WinKeySpec(vk: 0xBB, scan: 0x0D), // =
    0x2F: WinKeySpec(vk: 0xDB, scan: 0x1A), // [
    0x30: WinKeySpec(vk: 0xDD, scan: 0x1B), // ]
    0x31: WinKeySpec(vk: 0xDC, scan: 0x2B), // backslash
    0x32: WinKeySpec(vk: 0xDC, scan: 0x2B), // non-US #
    0x33: WinKeySpec(vk: 0xBA, scan: 0x27), // ;
    0x34: WinKeySpec(vk: 0xDE, scan: 0x28), // '
    0x35: WinKeySpec(vk: 0xC0, scan: 0x29), // `
    0x36: WinKeySpec(vk: 0xBC, scan: 0x33), // ,
    0x37: WinKeySpec(vk: 0xBE, scan: 0x34), // .
    0x38: WinKeySpec(vk: 0xBF, scan: 0x35), // /
    0x39: WinKeys.capsLock,
    0x3A: WinKeys.f1,
    0x3B: WinKeys.f2,
    0x3C: WinKeys.f3,
    0x3D: WinKeys.f4,
    0x3E: WinKeys.f5,
    0x3F: WinKeys.f6,
    0x40: WinKeys.f7,
    0x41: WinKeys.f8,
    0x42: WinKeys.f9,
    0x43: WinKeys.f10,
    0x44: WinKeys.f11,
    0x45: WinKeys.f12,
    0x46: WinKeys.printScreen,
    0x47: WinKeySpec(vk: 0x91, scan: 0x46), // Scroll Lock
    0x48: WinKeySpec(vk: 0x13, scan: 0x45), // Pause
    0x49: WinKeys.insert,
    0x4A: WinKeys.home,
    0x4B: WinKeys.pageUp,
    0x4C: WinKeys.delete,
    0x4D: WinKeys.end,
    0x4E: WinKeys.pageDown,
    0x4F: WinKeys.arrowRight,
    0x50: WinKeys.arrowLeft,
    0x51: WinKeys.arrowDown,
    0x52: WinKeys.arrowUp,
    0x53: WinKeySpec(vk: 0x90, scan: 0x45, isExtended: true),
    0x54: WinKeySpec(vk: 0x6F, scan: 0x35, isExtended: true),
    0x55: WinKeySpec(vk: 0x6A, scan: 0x37),
    0x56: WinKeySpec(vk: 0x6D, scan: 0x4A),
    0x57: WinKeySpec(vk: 0x6B, scan: 0x4E),
    0x58: WinKeySpec(vk: 0x0D, scan: 0x1C, isExtended: true),
    0x59: WinKeySpec(vk: 0x61, scan: 0x4F),
    0x5A: WinKeySpec(vk: 0x62, scan: 0x50),
    0x5B: WinKeySpec(vk: 0x63, scan: 0x51),
    0x5C: WinKeySpec(vk: 0x64, scan: 0x4B),
    0x5D: WinKeySpec(vk: 0x65, scan: 0x4C),
    0x5E: WinKeySpec(vk: 0x66, scan: 0x4D),
    0x5F: WinKeySpec(vk: 0x67, scan: 0x47),
    0x60: WinKeySpec(vk: 0x68, scan: 0x48),
    0x61: WinKeySpec(vk: 0x69, scan: 0x49),
    0x62: WinKeySpec(vk: 0x60, scan: 0x52),
    0x63: WinKeySpec(vk: 0x6E, scan: 0x53),
    0x64: WinKeySpec(vk: 0xE2, scan: 0x56), // ISO extra key
    0x65: WinKeySpec(vk: 0x5D, scan: 0x5D, isExtended: true), // Menu
    0x67: WinKeySpec(vk: 0xBB, scan: 0x0D), // keypad =
    0x68: WinKeySpec(vk: 0x7C, scan: 0x64), // F13
    0x69: WinKeySpec(vk: 0x7D, scan: 0x65),
    0x6A: WinKeySpec(vk: 0x7E, scan: 0x66),
    0x6B: WinKeySpec(vk: 0x7F, scan: 0x67),
    0x6C: WinKeySpec(vk: 0x80, scan: 0x68),
    0x6D: WinKeySpec(vk: 0x81, scan: 0x69),
    0x6E: WinKeySpec(vk: 0x82, scan: 0x6A),
    0x6F: WinKeySpec(vk: 0x83, scan: 0x6B),
    0x70: WinKeySpec(vk: 0x84, scan: 0x6C),
    0x71: WinKeySpec(vk: 0x85, scan: 0x6D),
    0x72: WinKeySpec(vk: 0x86, scan: 0x6E),
    0x73: WinKeySpec(vk: 0x87, scan: 0x76), // F24
    0x87: WinKeySpec(vk: 0xC1, scan: 0x73), // JIS ro
    0x89: WinKeySpec(vk: 0xDC, scan: 0x7D), // JIS yen
    0x90: WinKeySpec(vk: 0x15, scan: 0x72), // Kana / Hangul
    0x91: WinKeySpec(vk: 0x19, scan: 0x71), // Eisu / Hanja
    0x7F: WinKeySpec(vk: 0xAD, scan: 0x20, isExtended: true), // mute
    0x80: WinKeySpec(vk: 0xAF, scan: 0x30, isExtended: true), // vol up
    0x81: WinKeySpec(vk: 0xAE, scan: 0x2E, isExtended: true), // vol down
    0xE0: WinKeys.lCtrl,
    0xE1: WinKeys.lShift,
    0xE2: WinKeys.lAlt,
    0xE4: WinKeys.rCtrl,
    0xE5: WinKeys.rShift,
    0xE6: WinKeys.rAlt,
    0xE3: WinKeys.lWin,
    0xE7: WinKeySpec(vk: 0x5C, scan: 0x5C, isExtended: true),
  };
}
