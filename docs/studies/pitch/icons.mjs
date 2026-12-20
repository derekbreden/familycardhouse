const paths = {
  lock: '<rect x="4" y="10" width="16" height="12" rx="2"/><path d="M7 10V7a5 5 0 0 1 10 0v3m-5 4v4"/>',
  pause:
    '<rect x="5" y="3" width="5" height="18" rx="1" fill="currentColor" stroke="none"/><rect x="14" y="3" width="5" height="18" rx="1" fill="currentColor" stroke="none"/>',
  mic: '<path d="M9 5a3 3 0 0 1 6 0v5M9 9v2a3 3 0 0 0 4.8 2.4M5 10v1a7 7 0 0 0 12 5m2-4v-2m-7 8v4m-4 0h8M2 2l20 20"/>',
  video:
    '<path d="M3 3l18 18M6 5H4a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2M10 5h4a2 2 0 0 1 2 2v6m0-3 6-4v11l-3-2"/>',
  moon: '<path d="M10 3a9.2 9.2 0 1 0 11 12A9.2 9.2 0 0 1 10 3Z"/><path d="M18 2v6m-3-3h6"/>',
  close: '<path d="m5 5 14 14M19 5 5 19"/>',
  check: '<path stroke-width="3" d="m3 12 6 6L21 5"/>',
  pencil: '<path d="M3 21l1-5L18 2l4 4L8 20Z M15 5l4 4"/>',
  back: '<path d="M20 12H4m6-7-7 7 7 7"/>',
  replay: '<path d="M2 6v6h6M3 12a9 9 0 1 1 2.5 6"/>',
  fan: '<path d="M2 7l2-1 5 14-2 1zM7 4l2-.5 3 14-1 .3zM13 3l8 1-2 16-8-1z"/>',
  down: '<path d="M12 4v16m-7-7 7 7 7-7"/>',
};
export function icon(id) {
  return `<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[id]}</svg>`;
}
