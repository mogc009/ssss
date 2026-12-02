/// One Chrome user agent for the browser tab and the Google sign-in page.
/// Google ties a session to the browser it was created in, so both must look the same.
const String kChromeMobileUa =
    'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
const String kChromeDesktopUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

/// Where "open my Google account" goes: signed in, the chooser shows the account with one tap.
const String kGoogleAccountUrl = 'https://accounts.google.com/AccountChooser?continue=https%3A%2F%2Fmyaccount.google.com%2F';
