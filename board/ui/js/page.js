// The board shell entry. This stub renders the empty state into each view
// container; later tasks fetch and render real issues into the same nodes.
export function emptyState(text) {
  const el = document.createElement('div');
  el.className = 'empty';
  const heading = document.createElement('h2');
  heading.textContent = text;
  el.append(heading);
  return el;
}

function renderEmptyStates() {
  const views = [
    ['board', 'No issues yet'],
    ['graph', 'No issues yet'],
    ['needs-you', 'No issues yet'],
  ];
  for (const [id, text] of views) {
    const container = document.getElementById(id);
    if (container) container.replaceChildren(emptyState(text));
  }
}

renderEmptyStates();
