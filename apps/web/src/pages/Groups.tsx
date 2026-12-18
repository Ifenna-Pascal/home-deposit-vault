import { savingsVaultAbi } from '@hdv/abis';
import { useState } from 'react';
import { isAddress } from 'viem';
import { useAccount } from 'wagmi';
import { Icon } from '../components/Icon';
import { Modal } from '../components/Modal';
import { TxButton } from '../components/TxButton';
import { Addr, Avatar, Badge, Empty, Loading, Money, PageHead, Progress, statusLabel, statusTone } from '../components/ui';
import { type Group, useApi } from '../lib/api';
import { contracts } from '../lib/config';

function GroupCard({ g }: { g: Group }) {
  const [open, setOpen] = useState(false);
  const [invite, setInvite] = useState(false);
  const [invitee, setInvitee] = useState('');
  const detail = useApi<Group>(open ? `/groups/${g.id}` : null);
  const gid = BigInt(g.id);
  return (
    <article className="panel">
      <div className="row between">
        <div>
          <h3>{g.name}</h3>
          <p className="muted small">Group #{g.id} · created by <Addr a={g.creator} /></p>
        </div>
        {g.isInvited && <Badge tone="warn">Invited</Badge>}
        {g.isMember && <Badge tone="ok">Member</Badge>}
      </div>
      <div className="avatars">
        {g.members.map((m) => <Avatar key={m} a={m} size={34} />)}
        <span className="muted small">{g.members.length} of 5</span>
      </div>
      <div className="row gap">
        {g.isInvited && <TxButton label="Accept invite" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'acceptInvite', args: [gid] }} />}
        {g.isMember && <button className="secondary" onClick={() => setInvite(true)}><Icon name="plus" size={16} /> Invite</button>}
        <button className="secondary" onClick={() => setOpen(!open)}>{open ? 'Hide progress' : 'Group progress'}</button>
        {g.isMember && <TxButton secondary label="Leave" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'leaveGroup', args: [gid] }} />}
      </div>
      {open && <Loading q={detail} rows={1} />}
      {open && detail.data && (
        <div className="reveal-in">
          <div className="row between small"><span className="muted">Together</span><span><Money v={detail.data.totalDeposited ?? '0'} plain /> of <Money v={detail.data.totalTarget ?? '0'} /></span></div>
          <Progress value={BigInt(detail.data.totalDeposited ?? 0)} max={BigInt(detail.data.totalTarget ?? 0)} />
          <ul className="member-list">
            {detail.data.plans?.map((p) => (
              <li key={p.id}><Avatar a={p.owner} /><Addr a={p.owner} /><span className="grow"><Money v={p.deposited} plain /> / <Money v={p.target} /></span><Badge tone={statusTone(p.status)}>{statusLabel(p.status)}</Badge></li>
            ))}
          </ul>
        </div>
      )}
      <Modal open={invite} onClose={() => setInvite(false)} title="Invite someone" subtitle={`They get a request to join ${g.name}.`} size="sm"
        footer={<><button className="secondary" onClick={() => setInvite(false)}>Cancel</button>
          <TxButton label="Send invite" disabled={!isAddress(invitee)} request={isAddress(invitee) ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'inviteToGroup', args: [gid, invitee] } : null} onSuccess={() => { setInvitee(''); setInvite(false); }} /></>}>
        <label className="field">Wallet address<input value={invitee} onChange={(e) => setInvitee(e.target.value)} placeholder="0x…" /></label>
        {invitee && !isAddress(invitee) && <p className="err">That is not a valid wallet address.</p>}
      </Modal>
    </article>
  );
}

export function GroupsPage() {
  const { address } = useAccount();
  const q = useApi<Group[]>(address ? `/users/${address}/groups` : null);
  const [create, setCreate] = useState(false);
  const [name, setName] = useState('');
  if (!address) return <><PageHead title="Groups" /><Empty title="Connect your wallet" body="Groups are tied to your wallet address." /></>;
  return (
    <>
      <PageHead title="Groups" sub="Save with family or friends. Everyone keeps their own money. The group is for shared progress."
        actions={<button onClick={() => setCreate(true)}><Icon name="plus" size={16} /> New group</button>} />
      <Loading q={q} />
      {q.data?.length === 0 && <Empty title="No groups yet" body="Create one and invite up to four others." />}
      <div className="grid">{q.data?.map((g) => <GroupCard key={g.id} g={g} />)}</div>
      <Modal open={create} onClose={() => setCreate(false)} title="Create a group" subtitle="Up to five people can join." size="sm"
        footer={<><button className="secondary" onClick={() => setCreate(false)}>Cancel</button>
          <TxButton label="Create group" disabled={!name.trim()} request={name.trim() ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'createGroup', args: [name.trim()] } : null} onSuccess={() => { setName(''); setCreate(false); }} /></>}>
        <label className="field">Group name<input value={name} onChange={(e) => setName(e.target.value)} placeholder="The Okafor family" /></label>
      </Modal>
    </>
  );
}
