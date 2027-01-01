export function vehicleHeroText(i: {
  garageName?: string;
  garageSeeded?: boolean;
  settingsName: string;
  make: string;
  model: string;
  engineCode: string;
  year: number;
}): { title?: string; subtitle?: string } {
  const garage = i.garageName?.trim();
  const title =
    (!i.garageSeeded && garage) || i.settingsName.trim() || `${i.make} ${i.model}`.trim() || undefined;
  const subtitle = [i.engineCode.trim(), i.year > 0 ? String(i.year) : ""].filter(Boolean).join(" · ") || undefined;
  return { title, subtitle };
}
