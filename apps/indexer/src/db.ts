import { MongoClient, type Collection, type Db } from 'mongodb';
import { config } from './config';

/**
 * Collections
 *  events      raw decoded logs (activity feed + audit trail). _id = "<block>:<logIndex>"
 *  programs    latest on-chain Program (read with getProgram after every related event)
 *  plans       latest on-chain Plan
 *  groups      latest Group, plus members/invited tracked from events
 *  properties  NFT record + valuation history + share token info + sale offering
 *  holdings    share balances per (property, holder)
 *  compliance  approval/frozen state per wallet
 *  tokens      owner-allowed payment tokens
 *  meta        indexer cursor
 *
 * Big numbers (uint256) are stored as decimal STRINGS so nothing loses precision.
 */
export interface EventDoc {
  _id: string;
  contract: string;
  address: string;
  event: string;
  args: Record<string, unknown>;
  blockNumber: number;
  blockTimestamp: number;
  txHash: string;
  logIndex: number;
}

export interface ProgramDoc {
  _id: string; // programId
  token: string;
  name: string;
  enrollmentEnd: number;
  startTime: number;
  maturityTime: number;
  installmentCount: number;
  installmentInterval: number;
  graceSeconds: number;
  earlyExitFeeBps: number;
  minTarget: string;
  maxTarget: string;
  bonusPool: string;
  fundedPrincipal: string;
  frozenBonus: string;
  frozenFundedPrincipal: string;
  finalized: boolean;
  updatedAtBlock: number;
}

export interface PlanDoc {
  _id: string; // planId
  owner: string; // lowercase
  programId: string;
  groupId: string;
  target: string;
  deposited: string;
  lastDepositAt: number;
  state: number; // 0 Active, 1 Exited, 2 Closed
}

export interface GroupDoc {
  _id: string;
  creator: string;
  name: string;
  memberCount: number;
  planIds: string[];
  members: string[];
  invited: string[];
}

export interface PropertyDoc {
  _id: string; // tokenId
  issuer: string;
  documentHash: string;
  metadataURI: string;
  status: number; // 0 Draft, 1 Listed, 2 Delisted
  sharesAddress: string | null;
  createdAt: number;
  valuations: { amount: string; date: number; reportHash: string }[];
  shares: null | {
    name: string;
    symbol: string;
    totalSupply: string;
    offeringClosed: boolean;
    manager: string;
    paymentToken: string;
  };
  offering: null | {
    pricePerShare: string;
    treasury: string;
    sharesRemaining: string;
    startTime: number;
    endTime: number;
    minPurchase: string;
    maxPerWallet: string;
    state: number; // 0 Open, 1 Closed
    issuer: string;
  };
}

export interface HoldingDoc {
  _id: string;
  sharesAddress: string;
  tokenId: string;
  holder: string;
  balance: string;
}

export interface ComplianceDoc {
  _id: string; // wallet, lowercase
  approvedUntil: number;
  frozen: boolean;
}

export interface Collections {
  events: Collection<EventDoc>;
  programs: Collection<ProgramDoc>;
  plans: Collection<PlanDoc>;
  groups: Collection<GroupDoc>;
  properties: Collection<PropertyDoc>;
  holdings: Collection<HoldingDoc>;
  compliance: Collection<ComplianceDoc>;
  tokens: Collection<{ _id: string; allowed: boolean }>;
  meta: Collection<{ _id: string; value: number }>;
}

export interface Database {
  client: MongoClient;
  db: Db;
  c: Collections;
}

export async function connectDb(): Promise<Database> {
  const client = new MongoClient(config.mongoUri);
  await client.connect();
  const db = client.db(config.mongoDb);

  const c: Collections = {
    events: db.collection('events'),
    programs: db.collection('programs'),
    plans: db.collection('plans'),
    groups: db.collection('groups'),
    properties: db.collection('properties'),
    holdings: db.collection('holdings'),
    compliance: db.collection('compliance'),
    tokens: db.collection('tokens'),
    meta: db.collection('meta'),
  };

  await Promise.all([
    c.events.createIndex({ blockNumber: -1, logIndex: -1 }),
    c.events.createIndex({ contract: 1, event: 1, blockNumber: -1 }),
    c.events.createIndex({ 'args.saver': 1, blockNumber: -1 }),
    c.events.createIndex({ 'args.planId': 1, blockNumber: -1 }),
    c.events.createIndex({ 'args.programId': 1, blockNumber: -1 }),
    c.events.createIndex({ 'args.propertyId': 1, blockNumber: -1 }),
    c.events.createIndex({ address: 1, blockNumber: -1 }),
    c.plans.createIndex({ owner: 1 }),
    c.plans.createIndex({ programId: 1 }),
    c.plans.createIndex({ groupId: 1 }),
    c.groups.createIndex({ members: 1 }),
    c.groups.createIndex({ invited: 1 }),
    c.properties.createIndex({ sharesAddress: 1 }),
    c.holdings.createIndex({ holder: 1 }),
    c.holdings.createIndex({ tokenId: 1 }),
  ]);

  return { client, db, c };
}
