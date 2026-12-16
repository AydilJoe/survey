/// A vault record the web app wrote, shared by the vault tests.
library;

// Made by Node's WebCrypto with exactly the web app's calls (deriveKey /
// encryptWith in app/script.js): passcode "2468", salt bytes 1..16, iv bytes
// 200..211.
const webRecord =
    '{"v":1,"salt":"AQIDBAUGBwgJCgsMDQ4PEA==","iv":"yMnKy8zNzs/Q0dLT",'
    '"cipher":"hKeQQ8pd7nEg/PN7fXOR57Qd22415sbLy8Yjz2phKcTw6cyPvDxM2bQ84hyKtM'
    'tU49v9DcJhbrT3JttXuXwma+GfUxcOSivBOSHNlXTQ7sWEAWjRU5JCiOqf7JozAtCoaF4m'
    '0QFrmS5ETiEKkndiJgNJImKe7RffWeq+zT3LD1yyt58+/wPX/BC/rLZys0RLvScz"}';

const webState = {
  'income': [
    {
      'id': 'i1',
      'name': 'Salary',
      'amount': 5200,
      'month': '2026-12',
      'repeatNext': true,
    },
  ],
  'note': 'Nasi lemak ✓',
  'extraMonthly': 0,
};
