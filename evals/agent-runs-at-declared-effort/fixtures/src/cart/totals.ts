export type CartLine = { sku: string; quantity: number; unitCents: number };

export function subtotalCents(lines: CartLine[]): number {
  return lines.reduce((sum, line) => sum + line.quantity * line.unitCents, 0);
}

export function totalCents(lines: CartLine[], taxRate: number): number {
  const subtotal = subtotalCents(lines);
  return subtotal + Math.round(subtotal * taxRate);
}
