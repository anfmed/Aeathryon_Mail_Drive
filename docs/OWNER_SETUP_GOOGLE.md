# OWNER_SETUP_GOOGLE — "Continue with Google" চালু করার একবারের কাজ (আপনি, বিনামূল্যে)

**কেন লাগে:** Google সাধারণ password দিয়ে mail/Drive ঢুকতে দেয় না। K-9, Thunderbird, Google Drive-এর মতো সহজ "Continue with Google" পেতে অ্যাপের একটি **OAuth client** লাগে, যা Google Cloud-এ আপনার নামে নিবন্ধিত। এটি **অ্যাপের পরিচয়**, ব্যবহারকারীর password নয়।

## ধাপ (প্রায় ১৫ মিনিট)
1. https://console.cloud.google.com → **New project** ("Aethryon")।
2. **APIs & Services → Library**: **Gmail API** ও **Google Drive API** — দুটোই Enable।
3. **OAuth consent screen**: User type **External** → App name "Aethryon", আপনার ইমেইল দিন। **Scopes** যোগ: `https://mail.google.com/`, `https://www.googleapis.com/auth/drive`, `openid`, `email`।
4. **Test users**-এ আপনার (ও পরীক্ষাকারীদের) Gmail ঠিকানা যোগ করুন।
5. **Credentials → Create credentials → OAuth client ID → Application type: Desktop app** → Create। **Client ID** ও **Client secret** কপি করুন।
6. GitHub repo → Settings → Secrets and variables → Actions → **Variables** → *New repository variable*: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` (দুটোই **variable**; installed-app client-এর secret গোপন নয়)।
7. `ci` আবার চালান → অ্যাপে এখন "Continue with Google" কাজ করবে।

## সৎ সীমা (এড়ানো যায় না)
- **"Google hasn't verified this app" সতর্কবার্তা** আসবে (Advanced → Continue)। Gmail/Drive-এর পূর্ণ-প্রবেশ scope **restricted**; প্রকাশ্যে সবার জন্য ছাড়তে Google-এর যাচাই + (সম্ভবত) paid নিরাপত্তা-মূল্যায়ন লাগে (Phase 0, S01–S05)। **নিজের ও কয়েকজনের ব্যবহারে এটা লাগে না।**
- "Testing" অবস্থায় **সর্বোচ্চ ১০০ test user**, এবং **refresh token ৭ দিনে মেয়াদ শেষ** → সপ্তাহে একবার আবার sign-in। এড়াতে consent screen "In production"-এ নিন (তখনো unverified সতর্কবার্তা থাকে, কিন্তু ৭-দিনের সীমা যায়)।
- **Android-এ Desktop-type client + loopback redirect**: অনেক অ্যাপে কাজ করে, কিন্তু **আমি যাচাই করিনি (UNVERIFIED)** — না চললে ত্রুটি-বার্তা আমাকে পাঠান; তখন Android-এর জন্য আলাদা পথ বানাব।
- বিকল্প (কোনো সেটআপ ছাড়া): Gmail-এ **App Password** (2-Step Verification চালু রেখে myaccount.google.com/apppasswords) — "Email + password" ফর্মে সরাসরি চলে।

## Microsoft / Outlook (ঐচ্ছিক)
Microsoft Entra → App registrations → New → **Accounts in any organizational directory and personal Microsoft accounts** → Redirect URI: **Mobile and desktop** → `http://localhost`। Application (client) ID → GitHub variable `MS_CLIENT_ID`। (Microsoft redirect-এ port-পরিবর্তন মানে কি না — UNVERIFIED।)
