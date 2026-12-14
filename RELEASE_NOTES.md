## v1.3.0 更新内容 / What's New

### 🇨🇳 中文
- **数据更可信**：
  - 填写了 API Key 后，请求失败不再悄悄显示演示数据，而是说明原因（Key 无效、配额用尽、网络中断等），并提供重试或前往设置。
  - 网络故障时显示最近一次缓存结果，并标注获取时间。
  - 显示 Rejseplanen 的停运、部分停运和运营通告；没有实时数据的车次标为「计划时刻」，不再误标为准点。
  - 行程时长与换乘次数直接采用 API 数据，跨午夜行程计算正确。
- **提醒与实时卡片**：提醒和乘车中的通知卡片在重启后仍会保留；Android 上卡片会按行程阶段自动切换并在到达后消失，无需打开 App。
- **首次启动引导**：可填写 API Key（保存前先验证），或明确进入演示模式。
- **安全**：API Key 改为存放在系统安全存储（Android Keystore / iOS Keychain）。
- **体验**：实时大屏仅在页面可见时自动刷新；快速连续搜索不会再被旧结果覆盖；深色模式对比度与读屏标签改进；通知渠道名称跟随 App 语言。

### 🇬🇧 English
- **Trustworthy data**:
  - With an API key set, a failed request no longer falls back to demo data silently. The app says why (invalid key, quota, network…) and offers retry or Settings.
  - On network failures the last cached result is shown with its time.
  - Shows Rejseplanen cancellations, partial cancellations and service messages; departures without real-time data are marked "scheduled" instead of "on time".
  - Trip duration and transfers come straight from the API, and trips past midnight are calculated correctly.
- **Reminders and live card**: reminders and the live trip notification survive restarts. On Android the card advances through the trip and disappears after arrival without the app running.
- **First-run setup**: enter an API key (checked before saving) or choose demo mode explicitly.
- **Security**: the API key is stored in Android Keystore / iOS Keychain.
- **Polish**: the departure board only auto-refreshes while visible; quick repeated searches can no longer show stale results; better dark-mode contrast and screen reader labels; notification channel names follow the app language.

### 🇩🇰 Dansk
- **Pålidelige data**: Med en API-nøgle vises der aldrig demodata i stilhed ved fejl. Appen forklarer årsagen og tilbyder at prøve igen. Ved netværksfejl vises det seneste gemte resultat.
- Aflysninger, delvise aflysninger og driftsmeddelelser vises; afgange uden realtidsdata markeres som "planlagt".
- **Påmindelser og live-kort** overlever genstart, og live-kortet følger rejsen på Android uden at appen kører.
- **Første opstart**: indtast en API-nøgle (testes før den gemmes) eller vælg demotilstand.
- **Sikkerhed**: API-nøglen gemmes i Android Keystore / iOS Keychain.
- Bedre kontrast i mørk tilstand, skærmlæser-etiketter og notifikationskanaler på appens sprog.
