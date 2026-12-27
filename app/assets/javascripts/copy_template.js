// Export tabs can be loaded after the document is ready.
document.addEventListener('click', function (event) {
  var button = event.target.closest('.copy-template');
  if (!button) return;

  var container = button.closest('.export-template');
  var input = container.querySelector('input[readonly]');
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
