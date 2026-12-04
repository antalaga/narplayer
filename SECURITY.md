# Security policy

Narplayer plays files on your Mac. It has no network code, no account and no
analytics.

Please report a suspected vulnerability using GitHub's private **Report a
vulnerability** form in this repository's Security tab. Do not post private
files, exploit attachments or personal data in a public issue. If private
reporting is temporarily unavailable, open an issue asking for a private
contact, without the vulnerability details.

Only the latest release is supported. Narplayer hands files to macOS (AVFoundation
and ImageIO) to decode them. A flaw in a media format is usually in macOS, so keep
macOS up to date and avoid opening files from sources you do not trust.

Releases are built from this repository and are not Apple-notarized. Compare the
SHA-256 on the release page with your download.
