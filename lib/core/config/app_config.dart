/// Feature switches.
///
/// When true, a new account must open the link in the verification email
/// before using the app. Turn this on before real use: team invites rely on
/// verified emails (the Firestore rules always require a verified email to
/// accept an invite, whatever this switch says).
const bool requireEmailVerification = false;
