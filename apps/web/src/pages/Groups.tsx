import { savingsVaultAbi } from '@hdv/abis';
import { useState } from 'react';
import { isAddress } from 'viem';
import { useAccount } from 'wagmi';
import { TxButton } from '../components/TxButton';
import { Addr, Badge, Loading, Money, Progress, statusTone } from '../components/ui';
import { type Group, useApi } from '../lib/api';
import { contracts } from '../lib/config';

function GroupCard({ g }: { g: Group }) {
  const { address } = useAccount();
  const [invitee, setInvitee] = useState('');
  const [open, setOpen] = useState(false);
  const detail = useApi<Group>(open ? `/groups/${g.id}` : null);
  const gid = BigInt(g.id);
  const isCreator = address?.toLowerCase() === g.creator;

  return (
    <div className="card">
      <h3>
        #{g.id} {g.name} {g.isInvited && <Badge tone="warn">invited</Badge>} {g.isMember && <Badge tone="ok">member</Badge>}
      </h3>
      <p className="muted">
        {g.members.length} member{g.members.length === 1 ? '' : 's'} (max 5) · created by <Addr a={g.creator} />
      </p>
      <div className="row">
        {g.isInvited && (
          <TxButton label="Accept invite" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'acceptInvite', args: [gid] }} />
        )}
        {g.isMember && (
          <TxButton secondary label="Leave" request={{ address: contracts.vault, abi: savingsVaultAbi, functionName: 'leaveGroup', args: [gid] }} />
        )}
        <button className="secondary" onClick={() => setOpen(!open)}>
          {open ? 'Hide progress' : 'Show progress'}
        </button>
      </div>
      {g.isMember && (
        <div className="row">
          <input value={invitee} onChange={(e) => setInvitee(e.target.value)} placeholder="Invite wallet 0x…" style={{ width: 340 }} />
          <TxButton
            label="Invite"
            disabled={!isAddress(invitee)}
            request={isAddress(invitee) ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'inviteToGroup', args: [gid, invitee] } : null}
            onSuccess={() => setInvitee('')}
          />
          {isCreator && <span className="muted">(you created this group)</span>}
        </div>
      )}
      {open && <Loading q={detail} />}
      {open && detail.data && (
        <>
          <p>
            Group total: <Money v={detail.data.totalDeposited ?? '0'} /> of <Money v={detail.data.totalTarget ?? '0'} />
          </p>
          <Progress value={BigInt(detail.data.totalDeposited ?? 0)} max={BigInt(detail.data.totalTarget ?? 0)} />
          <table>
            <thead><tr><th>Plan</th><th>Saver</th><th>Saved</th><th>Status</th></tr></thead>
            <tbody>
              {detail.data.plans?.map((p) => (
                <tr key={p.id}>
                  <td>#{p.id}</td>
                  <td><Addr a={p.owner} /></td>
                  <td><Money v={p.deposited} /> / <Money v={p.target} /></td>
                  <td><Badge tone={statusTone(p.status)}>{p.status}</Badge></td>
                </tr>
              ))}
            </tbody>
          </table>
        </>
      )}
    </div>
  );
}

export function GroupsPage() {
  const { address } = useAccount();
  const q = useApi<Group[]>(address ? `/users/${address}/groups` : null);
  const [name, setName] = useState('');
  if (!address) return <><h1>Groups</h1><p>Connect your wallet to see your groups.</p></>;
  return (
    <>
      <h1>Saving groups</h1>
      <p className="muted">Save with friends or family. Everyone keeps their own money; the group is for shared progress.</p>
      <div className="card">
        <div className="row">
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Group name" />
          <TxButton
            label="Create group"
            disabled={!name.trim()}
            request={name.trim() ? { address: contracts.vault, abi: savingsVaultAbi, functionName: 'createGroup', args: [name.trim()] } : null}
            onSuccess={() => setName('')}
          />
        </div>
      </div>
      <Loading q={q} />
      {q.data?.map((g) => <GroupCard key={g.id} g={g} />)}
      {q.data?.length === 0 && <p className="muted">You are not in any group yet.</p>}
    </>
  );
}
