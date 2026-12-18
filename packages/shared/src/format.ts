/** USDC (and the mock) use 6 decimals. Never assume 18. */
export const USDC_DECIMALS = 6;

export function formatUnits6(value: bigint | string): string {
  const v = typeof value === 'string' ? BigInt(value) : value;
  const negative = v < 0n;
  const abs = negative ? -v : v;
  const whole = abs / 1_000_000n;
  const frac = (abs % 1_000_000n).toString().padStart(6, '0').replace(/0+$/, '');
  const wholeStr = whole.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  return `${negative ? '-' : ''}${wholeStr}${frac ? '.' + frac : ''}`;
}

/** "1,200.5" -> 1200500000n. Throws on bad input. */
export function parseUnits6(input: string): bigint {
  const clean = input.replace(/,/g, '').trim();
  if (!/^\d*(\.\d{0,6})?$/.test(clean) || clean === '' || clean === '.') {
    throw new Error('Enter a valid amount (up to 6 decimals)');
  }
  const [whole = '0', frac = ''] = clean.split('.');
  return BigInt(whole || '0') * 1_000_000n + BigInt(frac.padEnd(6, '0'));
}
