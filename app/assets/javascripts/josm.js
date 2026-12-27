// Export tabs can be loaded after the document is ready.
document.addEventListener('click', function (event) {
  var button = event.target.closest('.josm-copy');
  if (!button) return;

  var container = button.closest('.josm-export');
  var input = container.querySelector('.josm-template');
  var status = container.querySelector('[role="status"]');

  function manualCopy() {
    input.focus();
    input.select();
    status.textContent = button.dataset.manual;
  }

  if (!navigator.clipboard || !navigator.clipboard.writeText) {
    manualCopy();
    return;
  }

  navigator.clipboard.writeText(input.value).then(function () {
    status.textContent = button.dataset.success;
  }, manualCopy);
});
