/* AniShelf 046 — interactive airing timeline prototype */

const ASSETS = "../assets/";

const shows = {
  kimi: { title: "与你相恋到生命尽头", poster: "poster-kimi.jpg", dot: "orange" },
  sakamoto: { title: "在下坂本，有何贵干？", poster: "poster-sakamoto.jpg", dot: "orange" },
  kore: { title: "描绘直至生命尽头", poster: "poster-kore.jpg", dot: "green" },
  anohana: { title: "我们仍未知道那天所看见的花的名字。", poster: "poster-anohana.jpg", dot: "green" },
  mashin: { title: "机巧少女不会受伤", poster: "poster-mashin.jpg", dot: "green" },
  asagao: { title: "牵牛花与加濑同学", poster: "poster-asagao.jpg", dot: "green" },
  tensei: { title: "转生王女与天才千金的魔法革命", poster: "poster-tensei.jpg", dot: "gray" },
  bijutsu: { title: "这个美术社大有问题！", poster: "poster-bijutsu.jpg", dot: "green" },
  ojiisan: { title: "大叔喜欢可爱小玩意", poster: "poster-ojiisan.jpg", dot: "orange" },
};

const libraryOrder = [
  "kimi",
  "sakamoto",
  "kore",
  "anohana",
  "mashin",
  "asagao",
  "tensei",
  "bijutsu",
  "ojiisan",
];

const details = {
  ojiisan: {
    episodeNumber: 10,
    seasonEpisode: "S01E10",
    title: "小路课长与巴哥太郎",
    still: "still-ojiisan.jpg",
    meta: "今晚 23:30 · 24 分钟 · S01E10",
    overview:
      "某天休假，小路正沉浸在巴哥太郎毛绒玩偶带来的幸福中。原本和健太约好去可爱杂货店，但计划泡汤了，于是改成去健太家。到了那里，发现巴哥太郎的原型犬种——巴哥……",
    contentLanguage: "zh",
    sourceLabel: "TMDB · 简体中文",
    sourceTone: "blue",
    note: null,
  },
  kimi: {
    episodeNumber: 7,
    seasonEpisode: "S01E07",
    title: "もう怖くないよ",
    still: "still-kimi.jpg",
    meta: "明天 01:30 · 24 分钟 · S01E07",
    overview:
      "セイランの戦闘実力試験が始まった。しかし、圧倒的な実力差があるため、ミミは本気を出さずにセイランと相対する。そのことを悟ってしまったセイランは余計に空回りし、結果を出せないまま試験は終了。傷を負ったセイランに、ミミは心配して声を掛けるが――。",
    contentLanguage: "ja",
    sourceLabel: "TMDB · 日本語原文",
    sourceTone: "blue",
    note: "暂无简体中文剧集资料，已回退原产地语言。",
  },
};

const schedule = [
  {
    key: "12-6",
    month: 12,
    dayNum: "6",
    dow: "周日",
    relative: "今天",
    items: [
      {
        id: "kore",
        showId: "kore",
        ep: 10,
        time: "22:00",
        live: true,
        note: "TMDB 暂无下一集资料 · 仅显示 TVmaze 时间",
      },
      { id: "ojiisan", showId: "ojiisan", ep: 10, time: "23:30", detail: "ojiisan" },
    ],
  },
  {
    key: "12-7",
    month: 12,
    dayNum: "7",
    dow: "周一",
    relative: "明天",
    items: [
      { id: "kimi", showId: "kimi", ep: 7, time: "01:30", detail: "kimi" },
      {
        id: "anohana",
        showId: "anohana",
        ep: 3,
        time: "",
        expected: true,
        note: "TMDB 预计日期 · 等待 TVmaze 具体时间",
      },
    ],
  },
  {
    key: "12-8",
    month: 12,
    dayNum: "8",
    dow: "周二",
    relative: null,
    items: [{ id: "sakamoto", showId: "sakamoto", ep: 6, time: "22:30" }],
  },
  {
    key: "12-9",
    month: 12,
    dayNum: "9",
    dow: "周三",
    relative: null,
    items: [{ id: "tensei", showId: "tensei", ep: 9, time: "23:00" }],
  },
  {
    key: "12-10",
    month: 12,
    dayNum: "10",
    dow: "周四",
    relative: null,
    items: [{ id: "asagao", showId: "asagao", ep: 4, time: "21:30" }],
  },
  {
    key: "12-11",
    month: 12,
    dayNum: "11",
    dow: "周五",
    relative: null,
    items: [],
  },
  {
    key: "12-12",
    month: 12,
    dayNum: "12",
    dow: "周六",
    relative: null,
    items: [{ id: "bijutsu", showId: "bijutsu", ep: 7, time: "22:00" }],
  },
];

const historySchedule = [
  {
    key: "11-29",
    month: 11,
    dayNum: "29",
    dow: "周日",
    relative: null,
    items: [{ id: "ojiisan-past", showId: "ojiisan", ep: 9, time: "23:30", past: true }],
  },
  {
    key: "11-30",
    month: 11,
    dayNum: "30",
    dow: "周一",
    relative: null,
    items: [{ id: "anohana-past", showId: "anohana", ep: 2, time: "19:30", past: true }],
  },
  {
    key: "12-1",
    month: 12,
    dayNum: "1",
    dow: "周二",
    relative: null,
    items: [{ id: "kimi-past", showId: "kimi", ep: 6, time: "01:30", past: true }],
  },
  {
    key: "12-2",
    month: 12,
    dayNum: "2",
    dow: "周三",
    relative: null,
    items: [{ id: "sakamoto-past", showId: "sakamoto", ep: 5, time: "22:30", past: true }],
  },
  {
    key: "12-3",
    month: 12,
    dayNum: "3",
    dow: "周四",
    relative: null,
    items: [{ id: "tensei-past", showId: "tensei", ep: 8, time: "23:00", past: true }],
  },
  {
    key: "12-4",
    month: 12,
    dayNum: "4",
    dow: "周五",
    relative: null,
    items: [{ id: "asagao-past", showId: "asagao", ep: 3, time: "21:30", past: true }],
  },
  {
    key: "12-5",
    month: 12,
    dayNum: "5",
    dow: "周六",
    relative: null,
    items: [{ id: "bijutsu-past", showId: "bijutsu", ep: 6, time: "22:00", past: true }],
  },
];

const params = new URLSearchParams(window.location.search);
const initialPlatform = ["iphone", "ipad", "mac"].includes(params.get("platform"))
  ? params.get("platform")
  : "iphone";
const initialTheme = params.get("theme") === "dark" ? "dark" : "light";
const captureMode = params.has("capture");
const startClosed = params.has("closed");
const initialOpenId = params.get("open") || "ojiisan";
const initialHistory = ["3", "7"].includes(params.get("history")) ? params.get("history") : "off";
const wantsHistoryScroll = params.has("historyscroll") && initialHistory !== "off";
const initialMacView = params.get("macview") === "timeline" ? "timeline" : "library";

const initialHistoryDays =
  initialHistory === "off" ? [] : historySchedule.slice(-Number(initialHistory));
const initialHistoryItemId =
  initialHistoryDays[0]?.items[0]?.id || historySchedule[0].items[0].id;
let historyMode = initialHistory;
let macView = initialMacView;
let macSelectedId =
  params.get("select") || (wantsHistoryScroll ? initialHistoryItemId : "ojiisan");
let openItemId = initialOpenId === "none" ? null : initialOpenId;
let settingsOpen = params.has("settings");
let currentDayKey = "12-6";
let pendingPanelHistoryScroll = wantsHistoryScroll;
let pendingMacHistoryScroll = wantsHistoryScroll;
let lastHistoryRange = initialHistory !== "off" ? initialHistory : "3";
let toastTimer = null;
let panelInitialScrollDone = false;

const bells = new Set(["ojiisan", "sakamoto"]);

const body = document.body;
const posterGrid = document.getElementById("posterGrid");
const week = document.getElementById("week");
const macWeek = document.getElementById("macWeek");
const timeline = document.getElementById("timeline");
const macTimelineList = document.getElementById("macTimelineList");
const macTimelineScroll = document.getElementById("macTimelineScroll");
const macDetail = document.getElementById("macDetail");
const macTimelineView = document.getElementById("macTimelineView");
const libraryView = document.getElementById("libraryView");
const panelScroll = document.getElementById("panelScroll");
const scheduleButton = document.getElementById("scheduleButton");
const closeButton = document.getElementById("closeButton");
const scrim = document.getElementById("scrim");
const toast = document.getElementById("toast");
const bellCount = document.getElementById("bellCount");
const historyChip = document.getElementById("historyChip");
const historyChipLabel = document.getElementById("historyChipLabel");
const macHistoryChip = document.getElementById("macHistoryChip");
const macHistoryChipLabel = document.getElementById("macHistoryChipLabel");
const dateRange = document.getElementById("dateRange");
const workCount = document.getElementById("workCount");
const macDateRange = document.getElementById("macDateRange");
const macWorkCount = document.getElementById("macWorkCount");
const manageButton = document.getElementById("manageButton");
const manageLink = document.getElementById("manageLink");
const manageCount = document.getElementById("manageCount");
const macManageButton = document.getElementById("macManageButton");
const macManageCount = document.getElementById("macManageCount");
const timelineSettingsButton = document.getElementById("timelineSettingsButton");
const macSettingsButton = document.getElementById("macSettingsButton");
const settingsClose = document.getElementById("settingsClose");
const settingsDismiss = document.getElementById("settingsDismiss");
const historyToggle = document.getElementById("historyToggle");
const historyRange = document.getElementById("historyRange");

function posterSrc(show) {
  return `${ASSETS}${show.poster}`;
}

function bellSvg(filled = true) {
  return filled
    ? `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2a7 7 0 0 0-7 7v3.3c0 1.6-.6 3.1-1.7 4.3L2.1 18a1 1 0 0 0 .7 1.7h18.4a1 1 0 0 0 .7-1.7l-1.2-1.4A6.5 6.5 0 0 1 19 12.3V9a7 7 0 0 0-7-7Zm-2.2 16a2.2 2.2 0 0 0 4.4 0h-4.4Z"/></svg>`
    : `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9"/><path d="M10 21h4"/></svg>`;
}

function bellBadge() {
  return `<span class="row-bell" title="已开启提醒">${bellSvg(true)}</span>`;
}

function currentHistoryDays() {
  if (historyMode === "off") return [];
  return historySchedule.slice(-Number(historyMode));
}

function allDays() {
  return [...currentHistoryDays(), ...schedule];
}

function allItems() {
  return allDays().flatMap((day) => day.items);
}

function findItem(id) {
  return allItems().find((item) => item.id === id) || null;
}

function findDayForItem(item) {
  return allDays().find((day) => day.items.includes(item)) || null;
}

function firstFutureItemWithDetail() {
  for (const day of schedule) {
    for (const item of day.items) {
      if (item.detail) return item;
    }
  }
  return schedule.flatMap((day) => day.items)[0] || null;
}

function isPast(item) {
  return Boolean(item.past);
}

function renderLibrary() {
  posterGrid.innerHTML = libraryOrder
    .map((id) => {
      const show = shows[id];
      return `
        <article class="poster-card">
          <div class="poster-wrap">
            <img src="${posterSrc(show)}" alt="${show.title}" draggable="false" />
            <span class="poster-dot ${show.dot}" aria-hidden="true"></span>
          </div>
          <h3>${show.title}</h3>
        </article>`;
    })
    .join("");
}

function dayHasBell(day) {
  return day.items.some((item) => bells.has(item.id));
}

function renderWeekInto(container) {
  if (!container) return;
  container.innerHTML = schedule
    .map((day) => {
      const count = day.items.length;
      const label = day.relative || day.dow;
      const active = day.key === currentDayKey;
      const classes = [
        "week-day",
        active ? "is-active" : "",
        count === 0 ? "is-empty" : "",
        dayHasBell(day) ? "has-bell" : "",
      ]
        .filter(Boolean)
        .join(" ");
      return `
        <button type="button"
          class="${classes}"
          data-day-key="${day.key}"
          aria-label="${day.month}月${day.dayNum}日 ${day.dow}${count ? `，${count}集` : "，没有已收录的播出"}"
          aria-current="${active ? "date" : "false"}">
          <span class="dow">${label}</span>
          <span class="num">${day.dayNum}</span>
          <span class="wk-dot" aria-hidden="true"></span>
        </button>`;
    })
    .join("");
}

function renderWeek() {
  renderWeekInto(week);
}

function renderMacWeek() {
  renderWeekInto(macWeek);
}

function setWeekActive(dayKey) {
  [week, macWeek].forEach((container) => {
    if (!container) return;
    container.querySelectorAll(".week-day").forEach((day) => {
      const active = day.dataset.dayKey === dayKey;
      day.classList.toggle("is-active", active);
      day.setAttribute("aria-current", active ? "date" : "false");
    });
  });
}

function rowSub(item) {
  if (isPast(item)) {
    return `第 ${item.ep} 集 · <span class="past-tag">已播出</span>`;
  }

  if (item.live) {
    return `第 ${item.ep} 集 · <span class="live-text">正在播出</span> · 已播 8 分钟`;
  }

  if (item.expected) {
    return `第 ${item.ep} 集 · <span class="muted-text">TMDB 预计 · 时间待确认</span>`;
  }

  if (bells.has(item.id)) {
    return `第 ${item.ep} 集 · <span class="remind-text">提前 15 分钟提醒</span>`;
  }

  if (item.detail === "kimi") {
    return `第 ${item.ep} 集 · <span class="tag-inline">原文内容</span>`;
  }

  return `第 ${item.ep} 集`;
}

function rowDotClass(item) {
  if (isPast(item)) return "past";
  if (item.live) return "live";
  if (item.expected) return "dashed";
  if (bells.has(item.id)) return "on";
  return "";
}

function renderCard(item) {
  const show = shows[item.showId];
  const detail = details[item.detail];
  const isJa = detail.contentLanguage === "ja";
  const hasBell = bells.has(item.id);
  const infoIcon = `<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 7.6v.1"/></svg>`;

  return `
    <article class="ep-card" data-card-id="${item.id}" aria-label="${show.title} 下一集">
      <div class="card-main">
        <div class="still">
          <img src="${ASSETS}${detail.still}" alt="" draggable="false" />
          <span class="still-label">下一集</span>
        </div>
        <div class="card-copy">
          <div class="kicker"><span class="kicker-dot"></span>下一集 · 第 ${detail.episodeNumber} 集</div>
          <h3>${detail.title}</h3>
          <div class="card-meta">${detail.meta}</div>
          <p class="card-overview">${detail.overview}</p>
        </div>
      </div>
      ${
        detail.note
          ? `<div class="fallback-note">${infoIcon}<span>${detail.note}</span></div>`
          : ""
      }
      <div class="source-line">
        <span class="src green"><i class="dot"></i>TVmaze 确认</span>
        <span class="src ${isJa ? "amber" : "blue"}"><i class="dot"></i>${detail.sourceLabel}</span>
        <span class="sp">${detail.seasonEpisode}</span>
      </div>
      <div class="card-actions">
        <button type="button" class="bell-pill ${hasBell ? "on" : ""}" data-bell-toggle="${item.id}" aria-pressed="${hasBell}">
          ${hasBell ? bellSvg(true) : bellSvg(false)}
          <span>${hasBell ? "提醒已开启" : "开启提醒"}</span>
        </button>
        <span class="card-timing">${hasBell ? "提前 15 分钟" : "默认提前 15 分钟"}</span>
        <button type="button" class="card-link" data-open-work="${show.title}">
          查看作品
          <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg>
        </button>
      </div>
    </article>`;
}

function renderRow(item, day, isHistory) {
  const show = shows[item.showId];
  const past = Boolean(isHistory || isPast(item));
  const hasDetail = !past && Boolean(item.detail);
  const isOpen = hasDetail && item.id === openItemId;
  const rowClasses = [
    "ep-row",
    past ? "is-past" : "",
    hasDetail ? "has-detail" : "",
    isOpen ? "is-open" : "",
  ]
    .filter(Boolean)
    .join(" ");

  const timeText = item.expected ? "待定" : item.time;
  const timeClass = item.live ? "is-live" : item.expected ? "is-tbd" : "";
  const rowBell = !past && bells.has(item.id) ? bellBadge() : "";
  const note = past
    ? `已于${day.month}月${day.dayNum}日 ${item.time} 播出`
    : item.note || "";

  return `
    <button type="button"
      class="${rowClasses}"
      data-item-id="${item.id}"
      data-day-key="${day.key}"
      ${hasDetail ? `data-detail="${item.detail}" aria-expanded="${isOpen}"` : ""}
      ${note ? `data-note="${note}"` : ""}
      ${hasDetail ? "" : `aria-label="${show.title}，第 ${item.ep} 集，${timeText}${item.expected ? "，时间待确认" : ""}"`}>
      <span class="time ${timeClass}">${timeText}</span>
      <span class="rail" aria-hidden="true"><span class="dot ${rowDotClass(item)}"></span></span>
      <img class="row-poster" src="${posterSrc(show)}" alt="" draggable="false" />
      <span class="row-info">
        <span class="row-line">
          <span class="row-title">${show.title}</span>
          ${rowBell}
        </span>
        <span class="row-sub">${rowSub(item)}</span>
      </span>
      <svg class="row-chev" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 5l7 7-7 7"/></svg>
    </button>
    ${
      hasDetail
        ? `<div class="detail-wrap ${isOpen ? "is-open" : ""}" data-detail-for="${item.id}">
             <div class="detail-inner">${renderCard(item)}</div>
           </div>`
        : ""
    }`;
}

function renderDay(day, isHistory) {
  const count = day.items.length;
  const rows = day.items.map((item) => renderRow(item, day, isHistory)).join("");
  const dayTitle = isHistory ? day.dow : day.relative || day.dow;
  return `
    <section class="day-section" id="day-${day.key}" data-day-key="${day.key}" data-history="${isHistory}" aria-labelledby="day-title-${day.key}">
      <header class="day-head">
        <span class="day-title" id="day-title-${day.key}">${dayTitle}</span>
        <span class="day-date">${day.month}月${day.dayNum}日 ${day.dow}</span>
        <span class="day-count">${count ? `${count} 集` : "无播出"}</span>
      </header>
      <div class="rows">
        ${rows || `<p class="empty-day">这几天没有已收录的播出。</p>`}
      </div>
    </section>`;
}

function renderTimeline() {
  const history = currentHistoryDays();
  const historyIntro = history.length
    ? `<div class="history-divider" id="historyTop"><span>历史播出</span><b>前 ${historyMode} 天</b><span class="line"></span></div>`
    : "";
  timeline.innerHTML =
    historyIntro +
    history.map((day) => renderDay(day, true)).join("") +
    schedule.map((day) => renderDay(day, false)).join("");
}

function renderMacRow(item, day, isHistory) {
  const show = shows[item.showId];
  const past = Boolean(isHistory || isPast(item));
  const selected = item.id === macSelectedId;
  const classes = [
    "ep-row",
    "mac-row",
    past ? "is-past" : "",
    selected ? "is-selected" : "",
  ]
    .filter(Boolean)
    .join(" ");
  const timeText = item.expected ? "待定" : item.time;
  const timeClass = item.live ? "is-live" : item.expected ? "is-tbd" : "";
  const rowBell = !past && bells.has(item.id) ? bellBadge() : "";

  return `
    <button type="button"
      class="${classes}"
      data-item-id="${item.id}"
      data-day-key="${day.key}"
      aria-label="${show.title}，第 ${item.ep} 集，${timeText}">
      <span class="time ${timeClass}">${timeText}</span>
      <span class="rail" aria-hidden="true"><span class="dot ${rowDotClass(item)}"></span></span>
      <img class="row-poster" src="${posterSrc(show)}" alt="" draggable="false" />
      <span class="row-info">
        <span class="row-line">
          <span class="row-title">${show.title}</span>
          ${rowBell}
        </span>
        <span class="row-sub">${rowSub(item)}</span>
      </span>
    </button>`;
}

function renderMacDay(day, isHistory) {
  const count = day.items.length;
  const rows = day.items.map((item) => renderMacRow(item, day, isHistory)).join("");
  const dayTitle = isHistory ? day.dow : day.relative || day.dow;
  return `
    <section class="day-section" data-day-key="${day.key}" data-history="${isHistory}">
      <header class="day-head">
        <span class="day-title">${dayTitle}</span>
        <span class="day-date">${day.month}月${day.dayNum}日 ${day.dow}</span>
        <span class="day-count">${count ? `${count} 集` : "无播出"}</span>
      </header>
      <div class="rows">
        ${rows || `<p class="empty-day">这几天没有已收录的播出。</p>`}
      </div>
    </section>`;
}

function renderMacList() {
  const history = currentHistoryDays();
  const historyIntro = history.length
    ? `<div class="history-divider" id="historyTopMac"><span>历史播出</span><b>前 ${historyMode} 天</b><span class="line"></span></div>`
    : "";
  macTimelineList.innerHTML =
    historyIntro +
    history.map((day) => renderMacDay(day, true)).join("") +
    schedule.map((day) => renderMacDay(day, false)).join("");
}

function macSourceLine(timeSource, contentLabel) {
  return `
    <div class="source-line">
      <span class="src ${timeSource === "expected" ? "amber" : "green"}"><i class="dot"></i>${timeSource === "expected" ? "TMDB 预计" : "TVmaze 确认"}</span>
      ${contentLabel ? `<span class="src blue"><i class="dot"></i>${contentLabel}</span>` : ""}
    </div>`;
}

function renderMacDetail() {
  let item = findItem(macSelectedId);
  if (!item) {
    item = firstFutureItemWithDetail();
    macSelectedId = item ? item.id : null;
  }
  if (!item) {
    macDetail.innerHTML = "";
    return;
  }
  const day = findDayForItem(item);
  if (!day) {
    macDetail.innerHTML = "";
    return;
  }
  const show = shows[item.showId];

  if (isPast(item)) {
    macDetail.innerHTML = `
      <article class="mac-history-card">
        <div class="mac-history-top">
          <img src="${posterSrc(show)}" alt="" />
          <div>
            <span class="past-tag">已播出</span>
            <h2>${show.title}</h2>
            <p class="mac-history-meta">第 ${item.ep} 集 · ${day.month}月${day.dayNum}日 ${day.dow} ${item.time}</p>
          </div>
        </div>
        <p class="mac-history-note">该集已于 ${day.month}月${day.dayNum}日 ${item.time} 播出。历史记录只用于回看，不提供提醒。</p>
        <button type="button" class="card-link" data-open-work="${show.title}">查看作品 <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button>
      </article>`;
    return;
  }

  const detail = item.detail ? details[item.detail] : null;
  if (detail) {
    const isJa = detail.contentLanguage === "ja";
    const hasBell = bells.has(item.id);
    const infoIcon = `<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 7.6v.1"/></svg>`;
    macDetail.innerHTML = `
      <article class="mac-detail-card">
        <div class="mac-still">
          <img src="${ASSETS}${detail.still}" alt="" />
          <span class="mac-still-label">下一集</span>
        </div>
        <div class="mac-detail-body">
          <div class="kicker"><span class="kicker-dot"></span>下一集 · 第 ${detail.episodeNumber} 集</div>
          <h2>${detail.title}</h2>
          <div class="card-meta">${detail.meta}</div>
          <p class="card-overview">${detail.overview}</p>
          ${detail.note ? `<div class="fallback-note">${infoIcon}<span>${detail.note}</span></div>` : ""}
          <div class="source-line">
            <span class="src green"><i class="dot"></i>TVmaze 确认</span>
            <span class="src ${isJa ? "amber" : "blue"}"><i class="dot"></i>${detail.sourceLabel}</span>
            <span class="sp">${detail.seasonEpisode}</span>
          </div>
          <div class="mac-actions">
            <button type="button" class="bell-pill ${hasBell ? "on" : ""}" data-mac-bell-toggle="${item.id}" aria-pressed="${hasBell}">
              ${hasBell ? bellSvg(true) : bellSvg(false)}
              <span>${hasBell ? "提醒已开启" : "开启提醒"}</span>
            </button>
            <span class="card-timing">${hasBell ? "提前 15 分钟" : "默认提前 15 分钟"}</span>
            <button type="button" class="card-link" data-open-work="${show.title}">查看作品 <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button>
          </div>
        </div>
      </article>`;
    return;
  }

  const canRemind = Boolean(item.time) && !item.expected;
  const hasBell = bells.has(item.id);
  const meta = `${day.month}月${day.dayNum}日 ${day.dow} · ${item.time || "时间待定"} · 第 ${item.ep} 集`;
  const note = item.expected
    ? "TMDB 只有预计日期，尚无具体时间；暂时不能开启提醒。"
    : "TMDB 暂无剧集资料，仅显示 TVmaze 确认的播出时间。";
  macDetail.innerHTML = `
    <article class="mac-detail-card mac-simple">
      <div class="mac-simple-head">
        <img src="${posterSrc(show)}" alt="" />
        <div>
          <div class="kicker"><span class="kicker-dot"></span>即将播出</div>
          <h2>${show.title}</h2>
          <div class="card-meta">${meta}</div>
        </div>
      </div>
      <p class="mac-simple-copy">${note}</p>
      ${macSourceLine(item.expected ? "expected" : "tvmaze", "")}
      <div class="mac-actions">
        ${
          canRemind
            ? `<button type="button" class="bell-pill ${hasBell ? "on" : ""}" data-mac-bell-toggle="${item.id}" aria-pressed="${hasBell}">
                 ${hasBell ? bellSvg(true) : bellSvg(false)}
                 <span>${hasBell ? "提醒已开启" : "开启提醒"}</span>
               </button>
               <span class="card-timing">${hasBell ? "提前 15 分钟" : "默认提前 15 分钟"}</span>`
            : `<span class="card-timing">时间确认后可开启提醒</span>`
        }
        <button type="button" class="card-link" data-open-work="${show.title}">查看作品 <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button>
      </div>
    </article>`;
}

function renderMacView() {
  renderMacWeek();
  renderMacList();
  renderMacDetail();
}

function updateDateRange() {
  const start =
    historyMode === "off" ? "12月6日" : historyMode === "3" ? "12月3日" : "11月29日";
  const range = `${start} – 12月12日`;
  if (dateRange) dateRange.textContent = range;
  if (macDateRange) macDateRange.textContent = range;
  const futureShows = new Set(schedule.flatMap((day) => day.items.map((item) => item.showId)));
  if (workCount) workCount.textContent = String(futureShows.size);
  if (macWorkCount) macWorkCount.textContent = String(futureShows.size);
  const kicker =
    historyMode === "off"
      ? "资料库 · 接下来 7 天"
      : `资料库 · 含前 ${historyMode} 天历史`;
  const panelKicker = document.getElementById("panelKicker");
  const macKicker = document.getElementById("macKicker");
  if (panelKicker) panelKicker.textContent = kicker;
  if (macKicker) macKicker.textContent = kicker;
}

function updateBellCounts() {
  const count = String(bells.size);
  if (bellCount) bellCount.textContent = count;
  [manageCount, macManageCount].forEach((element) => {
    if (!element) return;
    element.textContent = count;
    element.hidden = bells.size === 0;
  });
}

function updateSidebarActive() {
  document.querySelectorAll("[data-mac-view]").forEach((button) => {
    button.classList.toggle("is-active", button.dataset.macView === macView);
  });
}

function contextSection(container, key) {
  return container ? container.querySelector(`[data-day-key="${key}"]`) : null;
}

function scrollPanelToKey(key, behavior = "auto") {
  const section = contextSection(timeline, key);
  if (!section) return;
  panelScroll.scrollTo({ top: Math.max(0, section.offsetTop), behavior });
  window.setTimeout(() => {
    updatePanelActive();
    updateHistoryChips();
  }, behavior === "smooth" ? 280 : 0);
}

function scrollMacToKey(key, behavior = "auto") {
  const section = contextSection(macTimelineList, key);
  if (!section) return;
  macTimelineScroll.scrollTo({ top: Math.max(0, section.offsetTop), behavior });
  window.setTimeout(() => {
    updateMacActive();
    updateHistoryChips();
  }, behavior === "smooth" ? 280 : 0);
}

function scrollPanelToToday() {
  scrollPanelToKey("12-6");
}

function scrollMacToToday() {
  scrollMacToKey("12-6");
}

function scrollPanelToHistory() {
  const marker = document.getElementById("historyTop");
  if (!marker) return;
  panelScroll.scrollTo({ top: Math.max(0, marker.offsetTop), behavior: captureMode ? "auto" : "smooth" });
  window.setTimeout(() => {
    updatePanelActive();
    updateHistoryChips();
  }, captureMode ? 0 : 280);
}

function scrollMacToHistory() {
  const marker = document.getElementById("historyTopMac");
  if (!marker) return;
  macTimelineScroll.scrollTo({ top: Math.max(0, marker.offsetTop), behavior: captureMode ? "auto" : "smooth" });
  window.setTimeout(() => {
    updateMacActive();
    updateHistoryChips();
  }, captureMode ? 0 : 280);
}

function panelIsInHistory() {
  const today = contextSection(timeline, "12-6");
  return historyMode !== "off" && today && panelScroll.scrollTop < today.offsetTop - 4;
}

function macIsInHistory() {
  const today = contextSection(macTimelineList, "12-6");
  return historyMode !== "off" && today && macTimelineScroll.scrollTop < today.offsetTop - 4;
}

function updateHistoryChip(element, label, inHistory) {
  if (!element) return;
  const enabled = historyMode !== "off";
  element.hidden = !enabled;
  if (!enabled) return;
  element.classList.toggle("is-back", Boolean(inHistory));
  if (label) label.textContent = inHistory ? "回到今天" : `前 ${historyMode} 天历史`;
}

function updateHistoryChips() {
  updateHistoryChip(historyChip, historyChipLabel, panelIsInHistory());
  updateHistoryChip(macHistoryChip, macHistoryChipLabel, macIsInHistory());
}

function toggleHistoryScroll(which) {
  if (historyMode === "off") return;
  if (which === "panel") {
    if (panelIsInHistory()) scrollPanelToToday();
    else scrollPanelToHistory();
  } else if (macIsInHistory()) {
    scrollMacToToday();
  } else {
    scrollMacToHistory();
  }
}

function updatePanelActive() {
  const sections = Array.from(timeline.querySelectorAll(".day-section"));
  if (!sections.length) return;
  const threshold = panelScroll.scrollTop + 40;
  let active = sections[0];
  for (const section of sections) {
    if (section.offsetTop <= threshold) active = section;
  }
  currentDayKey = active.dataset.history === "true" ? null : active.dataset.dayKey;
  setWeekActive(currentDayKey);
  updateHistoryChips();
}

function updateMacActive() {
  const sections = Array.from(macTimelineList.querySelectorAll(".day-section"));
  if (!sections.length) return;
  const threshold = macTimelineScroll.scrollTop + 40;
  let active = sections[0];
  for (const section of sections) {
    if (section.offsetTop <= threshold) active = section;
  }
  currentDayKey = active.dataset.history === "true" ? null : active.dataset.dayKey;
  setWeekActive(currentDayKey);
  updateHistoryChips();
}

function scrollPanelInitial() {
  if (panelInitialScrollDone) return;
  panelInitialScrollDone = true;
  if (pendingPanelHistoryScroll) {
    pendingPanelHistoryScroll = false;
    scrollPanelToHistory();
    return;
  }
  if (openItemId === "kimi") {
    scrollPanelToKey("12-7");
    return;
  }
  if (historyMode !== "off") {
    scrollPanelToToday();
    return;
  }
  panelScroll.scrollTop = 0;
  currentDayKey = "12-6";
  setWeekActive(currentDayKey);
  updateHistoryChips();
}

function renderSettingsState() {
  const enabled = historyMode !== "off";
  if (historyToggle) historyToggle.setAttribute("aria-checked", String(enabled));
  if (historyRange) historyRange.classList.toggle("is-enabled", enabled);
  if (historyRange) {
    historyRange.querySelectorAll("[data-history-option]").forEach((button) => {
      const active = enabled && button.dataset.historyOption === historyMode;
      button.classList.toggle("is-active", active);
      button.disabled = !enabled;
    });
  }
  [timelineSettingsButton, macSettingsButton].forEach((button) => {
    if (button) button.setAttribute("aria-expanded", String(settingsOpen));
  });
}

function openSettings() {
  settingsOpen = true;
  body.classList.add("settings-open");
  renderSettingsState();
}

function closeSettings() {
  settingsOpen = false;
  body.classList.remove("settings-open");
  renderSettingsState();
}

function toggleSettings() {
  if (settingsOpen) closeSettings();
  else openSettings();
}

function setHistoryMode(mode) {
  const next = mode === "3" || mode === "7" ? mode : "off";
  historyMode = next;
  if (next !== "off") lastHistoryRange = next;
  renderTimeline();
  renderMacView();
  updateDateRange();
  updateBellCounts();
  renderSettingsState();
  updateHistoryChips();
  scrollPanelToToday();
  scrollMacToToday();
  window.setTimeout(() => {
    updatePanelActive();
    updateMacActive();
  }, 60);
  showToast(next === "off" ? "历史播出已关闭" : `历史播出已开启 · 前 ${next} 天`);
}

function syncPlatformViews() {
  const isMac = body.dataset.platform === "mac";
  const showTimeline = isMac && macView === "timeline";
  if (libraryView) libraryView.hidden = showTimeline;
  if (macTimelineView) macTimelineView.hidden = !showTimeline;
  body.classList.toggle("mac-timeline-active", showTimeline);
  updateSidebarActive();

  if (!showTimeline) return;

  renderMacView();
  window.requestAnimationFrame(() => {
    if (pendingMacHistoryScroll) {
      pendingMacHistoryScroll = false;
      scrollMacToHistory();
    } else {
      scrollMacToToday();
    }
    updateMacActive();
  });
}

function setMacView(view) {
  macView = view === "timeline" ? "timeline" : "library";
  syncPlatformViews();
}

function refreshBellUI(itemId) {
  const item = findItem(itemId);
  if (!item) return;
  const hasBell = bells.has(itemId);

  [timeline, macTimelineList].forEach((container) => {
    if (!container) return;
    container.querySelectorAll(`.ep-row[data-item-id="${itemId}"]`).forEach((row) => {
      const line = row.querySelector(".row-line");
      if (!line) return;
      const existing = line.querySelector(".row-bell");
      if (hasBell && !existing) {
        line.insertAdjacentHTML("beforeend", bellBadge());
      } else if (!hasBell && existing) {
        existing.remove();
      }
      const sub = row.querySelector(".row-sub");
      if (sub) sub.innerHTML = rowSub(item);
      const dot = row.querySelector(".rail .dot");
      if (dot && !item.live && !item.expected && !isPast(item)) {
        dot.classList.toggle("on", hasBell);
      }
    });
  });

  const panelCard = timeline.querySelector(`[data-card-id="${itemId}"]`);
  if (panelCard) {
    const pill = panelCard.querySelector("[data-bell-toggle]");
    if (pill) {
      pill.classList.toggle("on", hasBell);
      pill.setAttribute("aria-pressed", String(hasBell));
      pill.innerHTML = `${hasBell ? bellSvg(true) : bellSvg(false)}<span>${hasBell ? "提醒已开启" : "开启提醒"}</span>`;
    }
    const timing = panelCard.querySelector(".card-timing");
    if (timing) timing.textContent = hasBell ? "提前 15 分钟" : "默认提前 15 分钟";
  }

  if (macSelectedId === itemId) renderMacDetail();
  renderWeek();
  renderMacWeek();
  setWeekActive(currentDayKey);
  updateBellCounts();
}

function toggleBell(itemId) {
  const item = findItem(itemId);
  if (!item) return;
  const wasOn = bells.has(itemId);
  if (wasOn) bells.delete(itemId);
  else bells.add(itemId);
  refreshBellUI(itemId);
  const show = shows[item.showId];
  showToast(wasOn ? `《${show.title}》提醒已关闭` : `《${show.title}》提醒已开启 · 提前 15 分钟`);
}

function closeAllDetails(exceptId = null) {
  timeline.querySelectorAll(".ep-row.is-open").forEach((row) => {
    if (row.dataset.itemId === exceptId) return;
    row.classList.remove("is-open");
    row.setAttribute("aria-expanded", "false");
    const wrap = row.nextElementSibling;
    if (wrap && wrap.classList.contains("detail-wrap")) {
      wrap.classList.remove("is-open");
    }
  });
}

function toggleDetail(row) {
  if (!row.classList.contains("has-detail")) return;
  const itemId = row.dataset.itemId;
  const isOpen = row.classList.contains("is-open");
  closeAllDetails(itemId);
  row.classList.toggle("is-open", !isOpen);
  row.setAttribute("aria-expanded", String(!isOpen));
  openItemId = isOpen ? null : itemId;
  const wrap = row.nextElementSibling;
  if (wrap && wrap.classList.contains("detail-wrap")) {
    wrap.classList.toggle("is-open", !isOpen);
  }
}

function selectMacItem(itemId) {
  macSelectedId = itemId;
  macTimelineList.querySelectorAll(".ep-row").forEach((row) => {
    row.classList.toggle("is-selected", row.dataset.itemId === itemId);
  });
  renderMacDetail();
}

function showToast(message) {
  if (!toast) return;
  toast.textContent = message;
  toast.classList.add("is-visible");
  window.clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => toast.classList.remove("is-visible"), 2100);
}

function setPanelOpen(open, returnFocus = false) {
  body.classList.toggle("panel-open", open);
  scheduleButton.setAttribute("aria-expanded", String(open));
  if (open) {
    window.setTimeout(updatePanelActive, 50);
  } else if (returnFocus) {
    scheduleButton.focus({ preventScroll: true });
  }
}

function updateDeviceCaption() {
  const labels = {
    iphone: "iPhone · 390 × 844",
    ipad: "iPad · 1024 × 768",
    mac: "Mac · 1180 × 760",
  };
  const caption = document.getElementById("deviceCaption");
  if (caption) caption.textContent = labels[body.dataset.platform] || labels.iphone;
  const captionContainer = document.querySelector(".device-caption");
  if (captionContainer && captionContainer.lastElementChild) {
    captionContainer.lastElementChild.textContent =
      `${body.dataset.theme === "dark" ? "深色外观" : "浅色外观"} · 示意数据`;
  }
}

function applyState() {
  body.dataset.platform = initialPlatform;
  body.dataset.theme = initialTheme;
  body.classList.toggle("capture", captureMode);
  body.classList.toggle("panel-open", !startClosed);
  scheduleButton.setAttribute("aria-expanded", String(!startClosed));

  document.querySelectorAll("[data-platform-choice]").forEach((button) => {
    const active = button.dataset.platformChoice === initialPlatform;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  document.querySelectorAll("[data-theme-choice]").forEach((button) => {
    const active = button.dataset.themeChoice === initialTheme;
    button.classList.toggle("is-active", active);
    button.setAttribute("aria-pressed", String(active));
  });
  updateDeviceCaption();
}

function wireInteractions() {
  scheduleButton.addEventListener("click", () => {
    if (body.dataset.platform === "mac") return;
    setPanelOpen(!body.classList.contains("panel-open"), true);
  });

  closeButton.addEventListener("click", () => setPanelOpen(false, true));
  scrim.addEventListener("click", () => setPanelOpen(false, true));

  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape") return;
    if (settingsOpen) {
      closeSettings();
      return;
    }
    if (body.classList.contains("panel-open") && body.dataset.platform !== "mac") {
      setPanelOpen(false, true);
    }
  });

  week.addEventListener("click", (event) => {
    const day = event.target.closest(".week-day");
    if (!day) return;
    currentDayKey = day.dataset.dayKey;
    setWeekActive(currentDayKey);
    scrollPanelToKey(day.dataset.dayKey, captureMode ? "auto" : "smooth");
  });

  macWeek.addEventListener("click", (event) => {
    const day = event.target.closest(".week-day");
    if (!day) return;
    currentDayKey = day.dataset.dayKey;
    setWeekActive(currentDayKey);
    scrollMacToKey(day.dataset.dayKey, captureMode ? "auto" : "smooth");
  });

  timeline.addEventListener("click", (event) => {
    const bellToggle = event.target.closest("[data-bell-toggle]");
    if (bellToggle) {
      event.stopPropagation();
      toggleBell(bellToggle.dataset.bellToggle);
      return;
    }
    const workLink = event.target.closest("[data-open-work]");
    if (workLink) {
      showToast(`演示：打开《${workLink.dataset.openWork}》`);
      return;
    }
    const row = event.target.closest(".ep-row");
    if (!row) return;
    if (row.classList.contains("has-detail")) {
      toggleDetail(row);
    } else if (row.dataset.note) {
      showToast(row.dataset.note);
    }
  });

  macTimelineList.addEventListener("click", (event) => {
    const row = event.target.closest(".ep-row");
    if (!row) return;
    selectMacItem(row.dataset.itemId);
  });

  macDetail.addEventListener("click", (event) => {
    const bellToggle = event.target.closest("[data-mac-bell-toggle]");
    if (bellToggle) {
      toggleBell(bellToggle.dataset.macBellToggle);
      return;
    }
    const workLink = event.target.closest("[data-open-work]");
    if (workLink) showToast(`演示：打开《${workLink.dataset.openWork}》`);
  });

  historyChip.addEventListener("click", () => toggleHistoryScroll("panel"));
  macHistoryChip.addEventListener("click", () => toggleHistoryScroll("mac"));

  manageButton.addEventListener("click", () => showToast("演示：打开“管理提醒”"));
  manageLink.addEventListener("click", () => showToast("演示：打开“管理提醒”"));
  macManageButton.addEventListener("click", () => showToast("演示：打开“管理提醒”"));

  timelineSettingsButton.addEventListener("click", toggleSettings);
  macSettingsButton.addEventListener("click", toggleSettings);
  settingsClose.addEventListener("click", closeSettings);
  settingsDismiss.addEventListener("click", closeSettings);

  historyToggle.addEventListener("click", () => {
    if (historyMode === "off") setHistoryMode(lastHistoryRange);
    else setHistoryMode("off");
  });

  historyRange.querySelectorAll("[data-history-option]").forEach((button) => {
    button.addEventListener("click", () => {
      if (historyMode === "off") return;
      setHistoryMode(button.dataset.historyOption);
    });
  });

  panelScroll.addEventListener("scroll", () => {
    window.requestAnimationFrame(() => {
      updatePanelActive();
      updateHistoryChips();
    });
  });

  macTimelineScroll.addEventListener("scroll", () => {
    window.requestAnimationFrame(() => {
      updateMacActive();
      updateHistoryChips();
    });
  });

  document.querySelectorAll("[data-mac-view]").forEach((button) => {
    button.addEventListener("click", () => setMacView(button.dataset.macView));
  });

  document.querySelectorAll("[data-platform-choice]").forEach((button) => {
    button.addEventListener("click", () => {
      const platform = button.dataset.platformChoice;
      body.dataset.platform = platform;
      if (platform === "mac" && initialMacView === "library" && macView === "library") {
        syncPlatformViews();
      }
      document.querySelectorAll("[data-platform-choice]").forEach((candidate) => {
        const active = candidate === button;
        candidate.classList.toggle("is-active", active);
        candidate.setAttribute("aria-pressed", String(active));
      });
      updateDeviceCaption();
      syncPlatformViews();
      window.setTimeout(() => {
        updatePanelActive();
        updateMacActive();
      }, 80);
    });
  });

  document.querySelectorAll("[data-theme-choice]").forEach((button) => {
    button.addEventListener("click", () => {
      const theme = button.dataset.themeChoice;
      body.dataset.theme = theme;
      document.querySelectorAll("[data-theme-choice]").forEach((candidate) => {
        const active = candidate === button;
        candidate.classList.toggle("is-active", active);
        candidate.setAttribute("aria-pressed", String(active));
      });
      updateDeviceCaption();
    });
  });
}

function init() {
  applyState();
  renderLibrary();
  renderWeek();
  renderMacWeek();
  renderTimeline();
  renderMacList();
  renderMacDetail();
  updateDateRange();
  updateBellCounts();
  renderSettingsState();
  wireInteractions();

  currentDayKey = "12-6";
  setWeekActive(currentDayKey);

  syncPlatformViews();

  window.requestAnimationFrame(() => {
    if (body.dataset.platform !== "mac") scrollPanelInitial();
    if (settingsOpen) openSettings();
  });

  window.setTimeout(() => {
    if (body.dataset.platform !== "mac" && !pendingPanelHistoryScroll) scrollPanelInitial();
    updateHistoryChips();
  }, 180);

  window.addEventListener("load", () => {
    // Re-measure after images, but never override an explicit history-scroll request.
    if (wantsHistoryScroll) return;
    if (body.dataset.platform !== "mac" && !pendingPanelHistoryScroll) {
      if (openItemId === "kimi") scrollPanelToKey("12-7");
      else if (historyMode !== "off") scrollPanelToToday();
    }
  });
}

init();

