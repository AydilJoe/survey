/// What this platform's build offers. The iPhone app goes to the App Store
/// with the privacy label it has had since 1.x (Purchase History, User ID),
/// so everything that would add a data type to it is left out there: Kira
/// AI+, the usage counts, and Google Drive backup (Google's sign-in counts
/// as a partner that collects data; the 1.x iPhone app had it off too).
///
/// To bring one back on iPhone, set its const to true, and before that build
/// goes out: put the wording back in ios/Runner/Info.plist (AI+ only, see
/// test/ios_offer_test.dart), the products and the label answers in App Store
/// Connect, and the store text. Android is never affected.
library;

import 'package:flutter/foundation.dart';

const kIosAiPlus = false;
const kIosUsageCounts = false;
const kIosGoogleDrive = false;

bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

/// Kira AI+: buying it, seeing it named, and anything sent to its server.
bool get aiPlusOffered => kIosAiPlus || !_ios;

/// The opt-in usage counts, their notice on Home and their Settings row.
bool get usageCountsOffered => kIosUsageCounts || !_ios;

/// Google Drive as a backup place.
bool get googleDriveOffered => kIosGoogleDrive || !_ios;
