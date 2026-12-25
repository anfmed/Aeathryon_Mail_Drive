# PROVIDER_REFERENCE (generated — do not edit; edit the catalogs, then run `python3 tools/gen_provider_reference.py`)

Every provider the apps know, how it connects, and whether the facts were checked against a source in this project.

## Email (22 entries)

| Provider | Connects via | Facts checked | Note |
|---|---|---|---|
| Gmail | oauth | yes | Google does not accept your normal password here. Use "Continue with Google", or create an App Password (myaccount.google.com/apppasswords). |
| Outlook.com / Hotmail / Live | oauth | yes | Microsoft no longer accepts passwords for mail apps. Use "Continue with Microsoft". |
| Microsoft 365 (work or school) | oauth | NO — unverified | Sign in with Microsoft. Your organisation may need to allow the app. |
| Yahoo Mail | appPassword | yes | Yahoo needs an app password (Account security). |
| iCloud Mail | appPassword | yes | iCloud needs an app-specific password (appleid.apple.com). |
| AOL Mail | appPassword | NO — unverified | AOL may need an app password. |
| Fastmail | appPassword | NO — unverified | Create an app password in Fastmail settings. |
| mailbox.org | ready | yes | — |
| Posteo | ready | yes | — |
| WEB.DE | ready | yes | Switch on "POP3/IMAP" in your WEB.DE settings first. |
| GMX | ready | NO — unverified | Switch on external mail-program access in your GMX settings first. |
| IONOS (1&1) | ready | yes | For addresses on your own domain hosted at IONOS. Outside Germany the names end in .com / .co.uk. |
| mail.de | ready | NO — unverified | — |
| Zoho Mail | appPassword | NO — unverified | Other regions use zoho.eu / zoho.in server names; turn on IMAP in Zoho settings. |
| Yandex Mail | appPassword | NO — unverified | Turn on IMAP and create an app password in Yandex ID settings. |
| Mail.ru | appPassword | NO — unverified | Create an "external apps" password in Mail.ru security settings. |
| QQ Mail | appPassword | NO — unverified | QQ uses an "authorization code" instead of your password. |
| NetEase 163 | appPassword | NO — unverified | 163/126 use an "authorization code" instead of your password. |
| Proton Mail | bridge | yes | Proton Mail needs its desktop Bridge app. Connecting through Bridge is not available in Aethryon yet. |
| Tuta (Tutanota) | notSupported | NO — unverified | Tuta deliberately offers no IMAP/SMTP access, so no third-party mail app can connect. Use the Tuta app. |
| HEY | notSupported | NO — unverified | HEY offers no IMAP/SMTP access, so third-party mail apps cannot connect. |
| Other (any IMAP/SMTP provider) | ready | yes | Type your address and password; the servers are detected automatically. |

## Cloud storage (34 entries)

| Provider | Status | Facts checked | Note |
|---|---|---|---|
| Google Drive | ready | NO — unverified | Continue with Google. Docs/Sheets download as PDF. Unverified-app warning and a 100-user limit apply (see OWNER_SETUP_GOOGLE). |
| Nextcloud | ready | yes | Just type the server name; the WebDAV path is added for you. An app password is best. |
| ownCloud | ready | yes | Type the full WebDAV address. |
| Seafile | ready | yes | Type your server address followed by /seafdav. |
| Any WebDAV server (NAS, hosting…) | ready | yes | Synology, QNAP, Apache/nginx WebDAV and similar. https is required (http only for this computer). |
| Koofr | webdavPreset | yes | Use an app password created in Koofr settings. |
| pCloud (Europe) | webdavPreset | yes | Paid plans only; not available while two-factor sign-in is on. |
| pCloud (US) | webdavPreset | yes | Paid plans only; not available while two-factor sign-in is on. |
| Yandex Disk | webdavPreset | yes | Create an app password. Yandex states that from 22 June 2026 WebDAV needs a Yandex 360 plan. |
| HiDrive (IONOS) | webdavPreset | yes | — |
| HiDrive (STRATO) | webdavPreset | yes | — |
| GMX Cloud | webdavPreset | yes | — |
| WEB.DE Online-Speicher | webdavPreset | yes | — |
| MagentaCLOUD | webdavPreset | yes | Use the separate "protocol password" from your account. |
| mailbox.org Drive | webdavPreset | yes | — |
| Mail.ru Cloud | webdavPreset | yes | — |
| kDrive (Infomaniak) | webdavPreset | yes | Paid plans only (disabled for free accounts). |
| Icedrive | webdavPreset | yes | Paid plans only. |
| STACK (TransIP) | webdavPreset | yes | Your STACK name is part of the address. |
| SWITCHdrive | webdavPreset | yes | — |
| wölkli | webdavPreset | yes | — |
| MEGA | helperApp | yes | MEGA is end-to-end encrypted, so it is reached through MEGA's own command-line app (MEGAcmd) running on this computer. Your MEGA password never enters Aethryon. |
| Any other service (via rclone) | helperApp | NO — unverified | rclone can open dozens of services (Jottacloud, Zoho WorkDrive, Backblaze B2, S3 …) as a local WebDAV server. |
| Dropbox | experimental | NO — unverified | Needs your own Dropbox app registration (client ID). Written, not yet verified against a real account. |
| OneDrive | experimental | NO — unverified | Needs your own Microsoft app registration (client ID). Written, not yet verified against a real account. |
| Box | planned | NO — unverified | Needs its own adapter (Box REST API). Not built yet. |
| S3-compatible storage (AWS S3, Backblaze B2, Wasabi, Cloudflare R2…) | planned | NO — unverified | Needs an S3 adapter. Not built yet. On a desktop, rclone can bridge it today. |
| Zoho WorkDrive | planned | NO — unverified | Needs its own adapter. Not built yet. On a desktop, rclone can bridge it today. |
| Jottacloud | planned | NO — unverified | Needs its own adapter. Not built yet. On a desktop, rclone can bridge it today. |
| Filen | planned | NO — unverified | End-to-end encrypted with its own client library. Not built yet. |
| iCloud Drive | unavailable | NO — unverified | Apple offers no public access for third-party apps on Android/Windows/Linux. |
| Proton Drive | unavailable | NO — unverified | End-to-end encrypted with no public API for third-party apps. |
| Sync.com / Tresorit | unavailable | NO — unverified | End-to-end encrypted services without a public API for third-party apps. |
| IDrive / Degoo | unavailable | yes | Reported to offer no WebDAV or public API. |

Email legend — ready: address + password · appPassword: address + app-specific password · oauth: "Continue with…" · bridge: needs a desktop helper · notSupported: the service has no IMAP/SMTP.
Storage legend — ready: sign in now · webdavPreset: username + password, address built in · helperApp: needs MEGAcmd/rclone on a computer · experimental: written, unverified · planned: not built · unavailable: no public access exists.
