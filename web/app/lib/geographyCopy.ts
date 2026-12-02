const en = {
  eyebrow: "Geographic Breakdown", visitors: "Profile Visitors", downloads: "Profile Downloads",
  visitorDescription: "Approximate locations of website visits", downloadDescription: "Approximate locations of tracked profile downloads",
  total: "Total recorded", cities: "Top Cities", regions: "Top Provinces / Regions", countries: "Top Countries",
  loading: "Loading geographic data…", unavailable: "Geographic data is temporarily unavailable.",
  empty: "No classified location data yet.", unclassified: "anonymous records have no classified location yet.", close: "Close geographic breakdown",
};
const ru: typeof en = {
  eyebrow: "География посещений", visitors: "Посетители профиля", downloads: "Скачивания профиля",
  visitorDescription: "Приблизительное местоположение посетителей сайта", downloadDescription: "Приблизительное местоположение скачиваний профиля",
  total: "Всего зарегистрировано", cities: "Популярные города", regions: "Популярные провинции / регионы", countries: "Популярные страны",
  loading: "Загрузка географических данных…", unavailable: "Географические данные временно недоступны.",
  empty: "Данных о местоположении пока нет.", unclassified: "анонимных записей пока без определённого местоположения.", close: "Закрыть географию посещений",
};
const uz: typeof en = {
  eyebrow: "Geografik taqsimot", visitors: "Profil tashrifchilari", downloads: "Profil yuklab olishlar",
  visitorDescription: "Sayt tashriflarining taxminiy joylashuvi", downloadDescription: "Profil yuklab olishlarning taxminiy joylashuvi",
  total: "Jami qayd etilgan", cities: "Eng faol shaharlar", regions: "Eng faol viloyatlar / hududlar", countries: "Eng faol mamlakatlar",
  loading: "Geografik ma’lumotlar yuklanmoqda…", unavailable: "Geografik ma’lumotlar vaqtincha mavjud emas.",
  empty: "Joylashuv ma’lumotlari hali mavjud emas.", unclassified: "ta anonim yozuvning joylashuvi hali aniqlanmagan.", close: "Geografik taqsimotni yopish",
};
export function geographyCopy(locale: string) { return locale === "ru" ? ru : locale === "uz" ? uz : en; }
