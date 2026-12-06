// Group My Apps entries into the same categories used by the Add page.
// Every app is placed in at most one section; anything left over goes last.
export function groupFolderApps(items, groups, nameOf = item => item.name ?? '', fallbackTitle = 'My Apps') {
  const remaining = new Set(items);
  const sections = [];
  for (const [title, names] of groups) {
    const entries = items.filter(item => remaining.has(item) &&
      names.some(name => name.toLowerCase() === String(nameOf(item) ?? '').toLowerCase()));
    if (!entries.length) continue;
    for (const item of entries) remaining.delete(item);
    sections.push([title, entries]);
  }
  const rest = items.filter(item => remaining.has(item));
  if (rest.length) sections.push([fallbackTitle, rest]);
  return sections;
}

// Apps offered by the folder editor. An app already saved in another folder is
// not available here, even through search. Members of the folder being edited
// stay visible and selected, including legacy duplicates from older builds.
export function folderPickerApps(folders, items, editingID, keyOf = item => item.key ?? item) {
  const editing = folders.find(folder => folder.id === editingID);
  const keep = new Set(editing?.appKeys ?? []);
  const assignedElsewhere = new Set(folders.filter(folder => folder.id !== editingID)
    .flatMap(folder => folder.appKeys));
  return items.filter(item => keep.has(keyOf(item)) || !assignedElsewhere.has(keyOf(item)));
}

// Folders other than the one being edited that still contain this app.
export function folderDuplicateNames(folders, appKey, editingID) {
  return folders.filter(folder => folder.id !== editingID && folder.appKeys.includes(appKey))
    .map(folder => folder.name);
}

// Apply an add/edit/rename to the folder list. Newly selected apps are removed
// from every other folder first, so the same app can only live in one place.
// Apps that already belonged to the edited folder are left alone in other
// folders: pre-existing Build 42 duplicates must be resolved by the user, never
// by a silent save.
export function applyFolderEdit(folders, folder, { name, appKeys = [], renameOnly = false } = {}) {
  const isNew = !folders.some(existing => existing.id === folder.id);
  if (renameOnly) {
    return folders.map(existing => existing.id === folder.id ? { ...existing, name } : existing);
  }
  const keys = [...appKeys];
  const previous = new Set(folders.find(existing => existing.id === folder.id)?.appKeys ?? []);
  const moved = keys.filter(key => !previous.has(key));
  const updated = folders.map(existing => existing.id === folder.id
    ? { ...existing, name, appKeys: keys }
    : { ...existing, appKeys: existing.appKeys.filter(key => !moved.includes(key)) });
  if (isNew) updated.push({ ...folder, name, appKeys: keys });
  return updated;
}

// Deleting a folder only drops the folder entry; its apps stay tracked in My Apps.
export function removeFolder(folders, folderID) {
  return folders.filter(folder => folder.id !== folderID);
}

// Forget folder members that are no longer tracked without touching the tracked list.
export function pruneFolderApps(folders, trackedKeys) {
  const tracked = new Set(trackedKeys);
  return folders.map(folder => ({ ...folder, appKeys: folder.appKeys.filter(key => tracked.has(key)) }));
}
