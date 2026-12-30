/// Lightweight bilingual dictionary (English + Meitei Mayek).
/// Production builds should migrate to generated ARB files (`flutter gen-l10n`)
/// and human review by a native Manipuri translator (docs/05_UI_UX_SPECIFICATION.md).
class ManipurStrings {
  final String locale;
  const ManipurStrings(this.locale);

  bool get isMeitei => locale == 'mni-Mtei';

  String get appTitle => isMeitei ? 'ꯃꯅꯤꯄꯨꯔ ꯁꯨꯄꯔ-ꯑꯦꯞ' : 'Manipur Super-App';
  String get driverAppTitle => isMeitei ? 'ꯃꯅꯤꯄꯨꯔ ꯗ꯭ꯔꯥꯏꯚꯔ' : 'Manipur Driver';
  String get chooseLanguage => isMeitei ? 'ꯂꯣꯟ ꯈꯜꯂꯨ' : 'Choose Language';
  String get phoneLabel => isMeitei ? 'ꯃꯣꯕꯥꯏꯜ ꯅꯝꯕꯔ' : 'Phone Number';
  String get otpLabel => isMeitei ? 'ꯑꯣ.ꯇꯤ.ꯄꯤ. (OTP)' : 'Enter 6-digit OTP';
  String get login => isMeitei ? 'ꯆꯪꯕ (Login)' : 'Login with OTP';
  String get adultConfirm => isMeitei
      ? 'ꯑꯩꯍꯥꯛ ꯆꯍꯤ 18 ꯁꯨꯔꯦ ꯑꯃꯁꯨꯡ ꯄ꯭ꯔꯥꯏꯚꯦꯁꯤ ꯅꯣꯇꯤꯁ ꯌꯥꯔꯦ'
      : 'I confirm I am 18+ and accept the DPDP Privacy Notice';
  String get ride => isMeitei ? 'ꯔꯥꯏꯗ (Ride)' : 'Ride';
  String get food => isMeitei ? 'ꯆꯤꯟꯖꯥꯛ (Food)' : 'Food';
  String get delivery => isMeitei ? 'ꯄꯥꯔ꯭ꯁꯦꯜ (Delivery)' : 'Delivery';
  String get pickup => isMeitei ? 'ꯍꯧꯔꯛꯐꯝ' : 'Pickup Landmark';
  String get destination => isMeitei ? 'ꯆꯠꯀꯗꯕ ꯃꯐꯝ' : 'Destination Landmark';
  String get getQuotes => isMeitei ? 'ꯚꯥꯔꯥ ꯌꯦꯡꯕ' : 'Check Fare Quotes';
  String get bookCash => isMeitei ? 'ꯀꯦꯁꯅꯥ ꯕꯨꯛ ꯇꯧꯕ' : 'Book (Cash)';
  String get rideOtp => isMeitei ? 'ꯔꯥꯏꯗ ꯑꯣ.ꯇꯤ.ꯄꯤ.' : 'Share OTP with Driver';
  String get callSupport => isMeitei ? 'ꯍꯦꯜꯄꯂꯥꯏꯟ ꯀꯣꯜ ꯇꯧꯕ' : 'Call Support';
  String get cancelRide => isMeitei ? 'ꯀꯦꯟꯁꯦꯜ ꯇꯧꯕ' : 'Cancel Ride';
  String get offlineBanner => isMeitei
      ? 'ꯑꯣꯐꯂꯥꯏꯟ — ꯁꯦꯚ ꯇꯧꯔꯕ ꯏ-ꯄꯥꯎ ꯎꯠꯂꯤ'
      : 'Offline — showing saved info (booking paused)';
  String get zonePausedTitle => isMeitei
      ? 'ꯁꯦꯕꯥ ꯃꯇꯝ ꯈꯔꯒꯤ ꯑꯣꯏꯅꯥ ꯂꯦꯞꯂꯤ'
      : 'Service temporarily paused in this zone';
  String get goOnline => isMeitei ? 'ꯑꯣꯟꯂꯥꯏꯟ ꯆꯪꯕ' : 'GO ONLINE';
  String get goOffline => isMeitei ? 'ꯑꯣꯐꯂꯥꯏꯟ ꯂꯦꯞꯄ' : 'GO OFFLINE';
  String get accept => isMeitei ? 'ꯌꯥꯕ (ACCEPT)' : 'ACCEPT';
  String get decline => isMeitei ? 'ꯌꯥꯗꯕ' : 'DECLINE';
  String get arrived => isMeitei ? 'ꯌꯧꯔꯦ' : 'I Have Arrived';
  String get startTrip => isMeitei ? 'ꯇ꯭ꯔꯤꯞ ꯍꯧꯕ' : 'Verify OTP & Start Trip';
  String get completeTrip => isMeitei ? 'ꯇ꯭ꯔꯤꯞ ꯂꯣꯏꯔꯦ' : 'Complete Trip (Cash Collected)';

  // Unified super-app navigation & service labels
  String get navHome => isMeitei ? 'ꯍꯣꯝ' : 'Home';
  String get navServices => isMeitei ? 'ꯁꯦꯕꯥ' : 'Services';
  String get navBookings => isMeitei ? 'ꯕꯨꯀꯤꯡ' : 'Bookings';
  String get navActivity => isMeitei ? 'ꯊꯕꯛ' : 'Activity';
  String get navProfile => isMeitei ? 'ꯄ꯭ꯔꯣꯐꯥꯏꯜ' : 'Profile';
  String get publicTransport => isMeitei ? 'ꯄꯕ꯭ꯂꯤꯛ ꯇ꯭ꯔꯥꯟꯁꯄꯣꯔ꯭ꯠ' : 'Public Transit';
  String get rideBooking => isMeitei ? 'ꯔꯥꯏꯗ ꯕꯨꯀꯤꯡ' : 'Ride Booking';
  String get foodDelivery => isMeitei ? 'ꯆꯤꯟꯖꯥꯛ ꯗꯦꯂꯤꯚꯔꯤ' : 'Food Delivery';
  String get parcelDelivery => isMeitei ? 'ꯄꯥꯔ꯭ꯁꯦꯜ ꯗꯦꯂꯤꯚꯔꯤ' : 'Parcel Delivery';
  String get searchPrompt => isMeitei
      ? 'ꯀꯗꯥꯏꯗ ꯆꯠꯀꯅꯤ ꯍꯥꯏꯕ ꯊꯤꯌꯨ?'
      : 'Where to or what do you need?';

  // Provider navigation labels
  String get navDashboard => isMeitei ? 'ꯗꯦꯁꯕꯣꯔ꯭ꯗ' : 'Home';
  String get navRequests => isMeitei ? 'ꯔꯤꯛꯋꯦꯁ꯭ꯠ' : 'Requests';
  String get navEarnings => isMeitei ? 'ꯁꯦꯜ ꯊꯨꯝ' : 'Earnings';
  String get navDocs => isMeitei ? 'ꯗꯣꯀꯨꯃꯦꯟ꯭ꯠ' : 'Docs';
}
