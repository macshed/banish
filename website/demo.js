const demo = document.querySelector('[data-demo]');
const modes = [...demo.querySelectorAll('.demo-modes button')];

for (const button of modes) {
  button.addEventListener('click', () => {
    for (const mode of modes) {
      const active = mode === button;
      mode.setAttribute('aria-pressed', String(active));
      document.getElementById(mode.getAttribute('aria-controls')).hidden = !active;
    }
  });
}

for (const form of demo.querySelectorAll('.demo-form')) {
  const checkboxes = [...form.querySelectorAll('input[type="checkbox"]:enabled')];
  const selection = form.querySelector('.demo-selection');
  const result = form.querySelector('.demo-result');
  const moved = result.querySelector('.demo-moved');
  const submit = form.querySelector('button[type="submit"]');
  const total = form.querySelector('.demo-total');
  const status = form.querySelector('.demo-status');

  const selected = () => checkboxes.filter(checkbox => checkbox.checked);

  function showSelection() {
    result.hidden = true;
    selection.hidden = false;
    selection.querySelector('h3').focus();
  }

  function updateTotal() {
    const files = selected();
    const size = files.reduce((sum, file) => sum + Number(file.dataset.size), 0);
    total.textContent = `${files.length} selected · ${size.toFixed(1)} MB`;
    submit.disabled = files.length === 0;
  }

  form.addEventListener('change', () => {
    status.hidden = true;
    updateTotal();
  });

  form.addEventListener('submit', event => {
    event.preventDefault();
    const files = selected();
    if (!files.length || selection.hidden) return;
    moved.replaceChildren(...files.map(file => {
      const item = document.createElement('li');
      item.textContent = file.closest('label').querySelector('.demo-file-name').textContent;
      return item;
    }));
    status.hidden = true;
    selection.hidden = true;
    result.hidden = false;
    result.querySelector('h3').focus();
  });

  form.querySelector('.demo-restore').addEventListener('click', () => {
    const count = moved.childElementCount;
    moved.replaceChildren();
    showSelection();
    status.hidden = false;
    status.textContent = count === 1 ? '1 sample file put back.' : `${count} sample files put back.`;
  });

  form.addEventListener('reset', event => {
    event.preventDefault();
    for (const checkbox of checkboxes) checkbox.checked = checkbox.defaultChecked;
    moved.replaceChildren();
    status.hidden = true;
    showSelection();
    updateTotal();
  });

  updateTotal();
}

demo.hidden = false;
