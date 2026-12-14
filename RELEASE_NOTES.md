## v1.4.0 更新内容 / What's New

### 🇨🇳 中文
- **全新布局**：
  - 底部导航精简为「行程规划 / 实时大屏 / 收藏」，设置移到右上角齿轮。
  - 行程规划：搜索卡片只保留起点、终点和「出发时间」「交通方式」两个按钮；修改任何条件都会自动重新查询；出结果后卡片折叠成一行摘要，结果占满屏幕。
  - 车站大屏：车站名放进标题栏，出发/到达和交通方式筛选合并成一行，下滑时自动收起；每行时间在左、显示「几分钟后」，站台在右。
  - 从收藏页打开车站或路线，会直接切换到对应页面，不再叠出第二个页面。
  - 查询前优先显示你的收藏路线和常走路线；API 设置移到设置页底部的「高级」。
- **一键回家 / 去公司**：设置一次家和公司，以后点一下就从你附近的车站规划路线。
- **附近发车**：车站大屏点定位按钮，把附近几个站点的车次合并在一个列表里，并标出该去哪个站。
- **车站地图**：在地图上查看周围车站，点击即可查看发车、步行导航或收藏。
- **收藏路线异常提醒**（需在设置中开启，需要 API Key）：后台约每 30 分钟检查收藏路线和回家/去公司路线，90 分钟内有车次取消或晚点 5 分钟以上时通知你，夜间不打扰。
- **桌面小组件（Android）**：在桌面显示常用车站接下来的车次，可在车站大屏菜单里更换车站。

### 🇬🇧 English
- **New layout**:
  - The bottom bar is now Trip / Board / Favourites; settings open from the gear at the top right.
  - Trip planner: the search card keeps only origin, destination and two buttons (time, modes). Any change searches again automatically, and once results show the card folds into a one-line summary.
  - Board: the station name is the title, departures/arrivals and the mode filter share one row and hide while scrolling, and each row shows the time and "in N min" on the left and the platform on the right.
  - Opening a station or route from Favourites switches to that tab instead of stacking a second screen.
  - Your saved and frequent routes come first before a search; API settings moved to "Advanced" at the end of Settings.
- **One-tap Home / Work**: set them once, then plan from the stop nearest to you with one tap.
- **Nearby departures**: the location button on the board merges the departures of the stops around you into one list, showing which stop to go to.
- **Stop map**: see the stops around you on a map; tap one to show its departures, walk there or save it.
- **Saved-route alerts** (turn on in Settings, needs an API key): about every 30 minutes the app checks your saved routes and home/work in the background and notifies you when a trip in the next 90 minutes is cancelled or 5+ minutes late. Quiet at night.
- **Home-screen widget (Android)**: the next departures from your station on the home screen; change the station from the board's menu.

### 🇩🇰 Dansk
- **Nyt layout**: Bundmenuen er nu Rejse / Tavle / Favoritter, og indstillinger åbnes fra tandhjulet. Søgekortet er enklere, søger automatisk og foldes sammen, når resultaterne vises. Tavlen viser tiden og "om N min" til venstre og sporet til højre.
- **Hjem / Arbejde med ét tryk** fra stoppestedet nærmest dig.
- **Afgange i nærheden**: afgange fra flere nære stoppesteder i én liste.
- **Stoppestedskort** med afgange, gåvej og favoritter.
- **Advarsler for gemte ruter** (slås til i Indstillinger, kræver API-nøgle): besked ved aflysning eller 5+ minutters forsinkelse inden for 90 minutter.
- **Widget på startskærmen (Android)** med de næste afgange fra din station.
