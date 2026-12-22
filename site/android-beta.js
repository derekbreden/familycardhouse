(() => {
  'use strict';

  const returnNote = document.getElementById('beta-return-note');
  if (returnNote && new URLSearchParams(location.search).get('from') === 'table') {
    returnNote.hidden = false;
  }
})();
