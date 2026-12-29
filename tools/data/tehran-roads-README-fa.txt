tehran-roads.geojson — شبکهٔ خیابان‌های اصلی غرب تهران از دادهٔ واقعی OpenStreetMap (ODbL)
مختصات محلی متری: مبدأ میدان آزادی (35.6997, 51.3380)، x به سمت شرق، z به سمت جنوب (مناسب گودو).
هر مسیر: class (motorway/trunk/primary/secondary) و name_fa (نام فارسی خیابان اگر در داده بوده).
خط‌ها با تلرانس ۱۰ متر ساده شده‌اند. برای ساخت چیدمان نقشه با فشرده‌سازی حدود ۱:۵ استفاده شود.

tehran-roads-full.json — مرحلهٔ ۱ بازسازی جاده‌ها (۲۰۲۶-۱۲-۲۹): ۸۱۴۱ راه OSM (motorway تا secondary و رمپ‌ها) با تگ کامل،
از artifact جاب osm-roads، با tools/osm/convert_roads.py مستقیم به مختصات بازی (۱:۳، مبدأ میدان آزادی، x شرق، z جنوب، دقت ۰٫۱ متر).
ساده‌سازی Douglas-Peucker با تلرانس ۳ متر واقعی. هر راه: [osm_id, class, name, tags, [x0,z0,x1,z1,...]]؛
tags فقط lanes، width، oneway (1/-1/0)، bridge، tunnel، layer، junction، maxspeed، divider، turn:lanes.
دوبانده‌ها در OSM دو خط یک‌طرفهٔ جدا هستند. منبع: OpenStreetMap contributors، ODbL.
