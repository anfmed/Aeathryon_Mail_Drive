# MEASURED_RESULTS — আসল ডিভাইসে প্রথম পরিমাপ (মালিকের screenshot থেকে, v10)
> উৎস: অ্যাপের ভেতরের Settings → Diagnostics (RSS = প্রক্রিয়ার resident মেমরি, **shared পাতাসহ**, তাই PSS/private-working-set-এর চেয়ে বেশি দেখায়)।
| ডিভাইস | অ্যাপ | মাপা (RSS now / peak) | প্রোটোকল-লক্ষ্য | রায় |
|---|---|---|---|---|
| Windows 10 Pro (Build 19045) | Drive | 113 MB / 113 MB | P-02 ≤ 150 MB | ✔ লক্ষ্যের ভেতরে (RSS ≥ private working set, তাই আসল সংখ্যা আরও কম) |
| Windows 10 Pro | Mail | 153 MB / 153 MB | P-02 ≤ 200 MB | ✔ |
| Android (Xiaomi, TP1A.220624.014 = Android 13) | Drive | 177 MB / 177 MB | P-03 ≤ 120 MB (**PSS**) | ❓ অমীমাংসিত — RSS ও PSS আলাদা মাপ |
| Android | Mail | 213 MB / 280 MB | P-03 ≤ 120 MB (**PSS**) | ❓ অমীমাংসিত |
**সৎ ব্যাখ্যা:** Android-এ আমি যা পেয়েছি তা RSS, লক্ষ্য PSS-এ। Flutter ইঞ্জিনের বড় shared লাইব্রেরি RSS-এ পুরো গোনা হয়, PSS-এ ভাগ করে। তাই ১২০ MB-এর সঙ্গে ১৭৭/২১৩ সরাসরি তুলনা **ন্যায্য নয়**। তবে Mail-এর peak ২৮০ MB নজরে রাখার মতো।
**পরের ধাপ (আপনার ফোনে, ২ মিনিট):** USB-debugging ছাড়াই — Settings → Apps → Aethryon Mail → Memory (বা Developer options → Running services)-এর সংখ্যা; অথবা PC-তে `adb shell dumpsys meminfo com.aethryon.mail_app` → "TOTAL PSS" লাইন। সেই সংখ্যা পেলে ADR-003 (Flutter) নিয়ে আসল রায় দেওয়া যাবে।
**Cold start (P-01):** Diagnostics-এর "First frame" Android-এ Drive 154 ms, Mail 8 ms (main() থেকে — ইঞ্জিন-চালুর সময় বাদ); Windows Drive-এ `n/a` (frame-callback তখনো চলেনি — আমার diagnostics-এর ত্রুটি, নিচে)। আসল cold-start-এর জন্য স্টপওয়াচ/`am start -W` লাগবে।
**জানা ত্রুটি:** Windows Drive-এ "First frame: n/a" — `StartupTimer.install()` frame-callback রেজিস্টার করে, কিন্তু Diagnostics কার্ড তার আগেই আঁকা হলে `n/a` থাকে। Refresh চাপলে বা পরের সংস্করণে ঠিক হবে (Drive: "Refresh" এখন ঠিক মান দেখাবে না যদি callback না চলে)।
