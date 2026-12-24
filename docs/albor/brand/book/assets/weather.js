let n = 0;
const LOBES = [[19, 38.5, 11], [32.5, 29.5, 15], [47, 38.5, 11]];
const BASE = 'M8 38.5V43.75A7.75 7.75 0 0 0 15.75 51.5H50.25A7.75 7.75 0 0 0 58 43.75V38.5Z';
const shapes = t => LOBES.map(([x, y, r]) => `<circle transform="${t}" cx="${x}" cy="${y}" r="${r}"/>`).join('') + `<path transform="${t}" d="${BASE}"/>`;
const T = { full: 'translate(0 0)', high: 'translate(3.2 -7.5) scale(.9)', higher: 'translate(3.2 -10) scale(.9)', back: 'translate(14.5 -9.5) scale(.72)' };

function icon(kind, size, dark = false) {
  const id = 'w' + (n++), small = size <= 24;
  const frostTop = 'rgba(255,255,255,.80)';
  const frostBot = dark ? 'rgba(214,222,234,.66)' : small ? 'rgba(196,206,222,.95)' : 'rgba(234,238,245,.80)';
  const backFrostBot = dark ? '#8F98A6' : '#CBD3DF';
  const defs = `
    <linearGradient id="${id}sun" x1="0" y1="0" x2="1" y2="1"><stop offset=".1" stop-color="#EC7446"/><stop offset=".9" stop-color="#F4B04B"/></linearGradient>
    <linearGradient id="${id}moon" x1="0" y1="0" x2="1" y2="1"><stop offset=".1" stop-color="#F6D9A0"/><stop offset=".9" stop-color="#FBEBC8"/></linearGradient>
    <linearGradient id="${id}blue" x1="0" y1="30" x2="0" y2="58" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#7CC4FA"/><stop offset="1" stop-color="#2F84E6"/></linearGradient>
    <linearGradient id="${id}frost" x1="0" y1="0" x2="0" y2="52" gradientUnits="userSpaceOnUse"><stop offset=".25" stop-color="${frostTop}"/><stop offset="1" stop-color="${frostBot}"/></linearGradient>
    <linearGradient id="${id}bfrost" x1="0" y1="2" x2="0" y2="28" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="${dark ? '#C9CED6' : '#F4F6FA'}"/><stop offset="1" stop-color="${backFrostBot}"/></linearGradient>
    <linearGradient id="${id}rimfade" x1="0" y1="0" x2="0" y2="52" gradientUnits="userSpaceOnUse"><stop offset=".2" stop-color="#fff"/><stop offset=".6" stop-color="#fff" stop-opacity=".25"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>
    <mask id="${id}rimmask"><rect width="64" height="64" fill="url(#${id}rimfade)"/></mask>
    <filter id="${id}shadow" x="-30%" y="-30%" width="160%" height="180%"><feGaussianBlur stdDeviation="${small ? 2.2 : 3.2}"/></filter>
    <filter id="${id}blur" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="3"/></filter>
    <filter id="${id}rim" x="-10%" y="-10%" width="120%" height="120%"><feMorphology in="SourceAlpha" operator="erode" radius=".7" result="in"/>
      <feComposite in="SourceAlpha" in2="in" operator="out" result="e"/><feFlood flood-color="#fff"/><feComposite in2="e" operator="in"/><feGaussianBlur stdDeviation=".45"/></filter>
    <mask id="${id}moonmask"><rect width="64" height="64" fill="#fff"/><circle cx="__MX" cy="__MY" r="__MR" fill="#000"/></mask>`;

  // What sits behind the cloud, and where the cloud goes.
  let t = T.full, behind = '', cloudOn = true, alone = '';
  const sun = (cx, cy, r) => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="url(#${id}sun)"/>`;
  let moonCut = [0, 0, 0];
  const moon = (cx, cy, r) => { moonCut = [cx + r * .5, cy - r * .42, r * .82]; return `<circle cx="${cx}" cy="${cy}" r="${r}" fill="url(#${id}moon)" mask="url(#${id}moonmask)"/>`; };
  const rain = () => [[22.5, 35], [32.5, 37], [42.5, 35]].map(([x, y]) => `<path d="M${x} ${y}L${x - 2.6} ${y + 10}" stroke="url(#${id}blue)" stroke-width="3.6" stroke-linecap="round"/>`).join('');
  const bolt = () => `<path d="M35.5 29 L26.5 43.5 H32.8 L29.4 56 L41.6 39.6 H35 L38.6 29 Z" fill="url(#${id}blue)" stroke="url(#${id}blue)" stroke-width="1.2" stroke-linejoin="round"/>`;
  // six-armed flakes: three crossing strokes with rounded ends, small V tips only at large sizes
  const flake = (x, y, r) => [0, 60, 120].map(a => { const c = Math.cos(a * Math.PI / 180), s2 = Math.sin(a * Math.PI / 180);
    let d = `M${x - r * s2} ${y - r * c}L${x + r * s2} ${y + r * c}`;
    if (!small) [1, -1].forEach(k => { const tx = x + k * r * .58 * s2, ty = y + k * r * .58 * c, b = r * .3;
      [-1, 1].forEach(j => { const ang = (a + j * 50) * Math.PI / 180; d += `M${tx} ${ty}L${tx + k * b * Math.sin(ang)} ${ty + k * b * Math.cos(ang)}`; }); });
    return `<path d="${d}" stroke="url(#${id}blue)" stroke-width="${small ? 2.3 : 1.7}" stroke-linecap="round" stroke-linejoin="round" fill="none"/>`; }).join('');
  const snow = () => (small ? [[23, 49, 5.6], [42, 49, 5.6]] : [[20.5, 47.5, 4.8], [44.5, 47.5, 4.8], [32.5, 53, 4.8]]).map(([x, y, r]) => flake(x, y, r)).join('');
  const backCloud = () => `<g filter="url(#${id}shadow)" opacity="${dark ? .4 : .14}" fill="${dark ? '#000' : '#4A5D7E'}" transform="translate(0 2.5)">${shapes(T.back)}</g>
    <g fill="url(#${id}bfrost)">${shapes(T.back)}</g><g mask="url(#${id}rimmask)"><g filter="url(#${id}rim)" opacity=".5">${shapes(T.back)}</g></g>`;
  switch (kind) {
    case 'sun': cloudOn = false; alone = sun(32, 32, 17); break;
    case 'moon': cloudOn = false; alone = moon(30, 33, 17); break;
    case 'partly': behind = sun(42, 21, 13.5); break;
    case 'nightcloud': behind = moon(46.5, 16, 12.5); break; // owner picked C: the clear-night crescent, raised above the cloud
    case 'cloudy': behind = backCloud(); break;
    case 'rain': t = T.high; behind = rain(); break;
    case 'storm': t = T.high; behind = bolt(); break;
    case 'snow': t = T.high; behind = snow(); break;
    case 'fog': t = T.higher; behind = ''; break;
  }
  const fog = kind === 'fog' ? [[14, 42.5, 36], [20, 50, 30]].map(([x, y, w]) => `<rect x="${x}" y="${y}" width="${w}" height="4.6" rx="2.3" fill="url(#${id}frost)"/><rect x="${x}" y="${y}" width="${w}" height="4.6" rx="2.3" fill="none" stroke="#fff" stroke-opacity=".7" stroke-width=".6"/>`).join('') : '';
  const fogShadow = kind === 'fog' ? [[14, 42.5, 36], [20, 50, 30]].map(([x, y, w]) => `<rect x="${x}" y="${y + 2}" width="${w}" height="4.6" rx="2.3"/>`).join('') : '';
  let body;
  if (!cloudOn) {
    const shadow = `<g filter="url(#${id}shadow)" opacity="${dark ? .45 : .2}" fill="${dark ? '#000' : '#8A5A3A'}" transform="translate(0 3)">${kind === 'sun' ? '<circle cx="32" cy="32" r="16"/>' : `<circle cx="30" cy="33" r="16" mask="url(#${id}moonmask)"/>`}</g>`;
    body = shadow + alone;
  } else {
    body = `<g filter="url(#${id}shadow)" opacity="${dark ? .5 : small ? .38 : .22}" transform="translate(0 ${small ? 3 : 4.5})" fill="${dark ? '#000' : '#4A5D7E'}">${shapes(t)}${fogShadow}</g>
      <mask id="${id}out"><rect width="64" height="64" fill="#fff"/><g fill="#000">${shapes(t)}</g></mask>
      <clipPath id="${id}in">${shapes(t)}</clipPath>
      <g mask="url(#${id}out)">${behind}</g>
      <g clip-path="url(#${id}in)"><g filter="url(#${id}blur)">${behind}</g><rect width="64" height="64" fill="url(#${id}frost)"/></g>
      <g mask="url(#${id}rimmask)"><g filter="url(#${id}rim)" opacity="${dark ? .45 : small ? .5 : .6}">${shapes(t)}</g></g>${fog}`;
  }
  const d = defs.replace('__MX', moonCut[0]).replace('__MY', moonCut[1]).replace('__MR', moonCut[2]);
  return `<svg width="${size}" height="${size}" viewBox="0 0 64 64" style="display:block;overflow:visible"><defs>${d}</defs>${body}</svg>`;
}
// Albor brand book: draw every [data-weather] from the approved sketch's own function above.
window.alborWeather = icon;
document.querySelectorAll("[data-weather]").forEach(el => {
  const dark = el.dataset.dark === "1" || (el.dataset.dark == null && document.documentElement.dataset.theme === "dark");
  el.innerHTML = icon(el.dataset.weather, +(el.dataset.size || 64), dark);
});
