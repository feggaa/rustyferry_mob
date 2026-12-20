

export function bytes(size: number) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  const unit = Math.min(
    units.length - 1,
    Math.floor(Math.log10(Math.max(size, 1)) / 3),
  );
  return `${(size / 1000 ** unit).toFixed(unit ? 1 : 0)} ${units[unit]}`;
}
