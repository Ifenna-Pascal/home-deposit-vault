export const short = (a: string) => `${a.slice(0, 6)}…${a.slice(-4)}`;
export const date = (ts: number) => new Date(ts * 1000).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
export const dateTime = (ts: number) => new Date(ts * 1000).toLocaleString();
export const bpsPct = (bps: number) => `${(bps / 100).toFixed(2).replace(/\.?0+$/, '')}%`;
export const days = (sec: number) => (sec % 86400 === 0 ? `${sec / 86400} d` : `${(sec / 86400).toFixed(2)} d`);
