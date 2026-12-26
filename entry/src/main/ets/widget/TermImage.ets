export function termImage(term: string): Resource {
  switch (term) {
    case '小寒': return $r('app.media.term_minor_cold');
    case '大寒': return $r('app.media.term_major_cold');
    case '立春': return $r('app.media.term_spring_start');
    case '雨水': return $r('app.media.term_rain');
    case '惊蛰': return $r('app.media.term_thunder');
    case '春分': return $r('app.media.term_spring_equinox');
    case '清明': return $r('app.media.term_clear');
    case '谷雨': return $r('app.media.term_grain_rain');
    case '立夏': return $r('app.media.term_summer_start');
    case '小满': return $r('app.media.term_grain');
    case '芒种': return $r('app.media.term_awn');
    case '夏至': return $r('app.media.term_summer_solstice');
    case '小暑': return $r('app.media.term_minor_heat');
    case '大暑': return $r('app.media.term_major_heat');
    case '立秋': return $r('app.media.term_autumn_start');
    case '处暑': return $r('app.media.term_heat_end');
    case '白露': return $r('app.media.term_dew');
    case '秋分': return $r('app.media.term_autumn_equinox');
    case '寒露': return $r('app.media.term_cold_dew');
    case '霜降': return $r('app.media.widget_persimmon');
    case '立冬': return $r('app.media.term_winter_start');
    case '小雪': return $r('app.media.term_light_snow');
    case '大雪': return $r('app.media.term_heavy_snow');
    case '冬至': return $r('app.media.term_winter_solstice');
    default: return $r('app.media.calendar');
  }
}
