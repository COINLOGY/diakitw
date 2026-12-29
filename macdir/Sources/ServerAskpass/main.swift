import Security
import MacdirCore
import Darwin
// Only this SSH helper is noninteractive. Never prompt for Keychain access.
guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
    exit(1)
}
exit(ServerAskpass.run())
