let dismissTimer;

export function showNotification(message) {
  const notice = document.querySelector('#app-notification > span');
  if (!notice) return;

  clearTimeout(dismissTimer);
  notice.textContent = message;
  dismissTimer = setTimeout(() => { notice.textContent = ''; }, 3000);
}
