import { NavLink, Navigate, Route, Routes, useLocation } from 'react-router-dom';
import { useEffect, useState } from 'react';
import { isDveRole, useAuth } from './lib/auth';
import { Spinner } from './components/ui';
import Login from './pages/Login';
import Dashboard from './pages/Dashboard';
import Consultants from './pages/Consultants';
import ConsultantDetail from './pages/ConsultantDetail';
import Genealogy from './pages/Genealogy';
import Orders from './pages/Orders';
import Products from './pages/Products';
import Closings from './pages/Closings';
import Payouts from './pages/Payouts';
import EmiClaims from './pages/EmiClaims';
import Rewards from './pages/Rewards';
import Leads from './pages/Leads';
import Notifications from './pages/Notifications';
import Settings from './pages/Settings';
import Ranks from './pages/Ranks';
import MonthlyClosing from './pages/MonthlyClosing';
import Staff from './pages/Staff';
import AuditLog from './pages/AuditLog';
import Points from './pages/Points';
import Quotes from './pages/Quotes';
import Packages from './pages/Packages';
import Dispatch from './pages/Dispatch';
import DveAccount from './pages/DveAccount';
import Emails from './pages/Emails';
import Binary from './pages/Binary';
import Duplicates from './pages/Duplicates';
import AppRelease from './pages/AppRelease';

const nav = [
  { group: 'Overview', items: [['/', 'Dashboard', '◧']] },
  { group: 'Network', items: [['/consultants', 'Consultants', '👥'], ['/genealogy', 'Genealogy', '🌳'], ['/duplicates', 'Duplicate check', '🔎']] },
  { group: 'Business', items: [['/orders', 'Orders', '🧾'], ['/quotes', 'Quotes & Leads', '📝'], ['/points', 'RB Points', '🪙'], ['/products', 'Products', '📦'], ['/packages', 'Fast quote packages', '🏠'], ['/leads', 'Website enquiries', '📨']] },
  { group: 'DVE Automation', items: [['/dispatch', 'Dispatch & LR', '🚚'], ['/dve-account', 'DVE account', '📒'], ['/emails', 'Emails', '✉']] },
  { group: 'Compensation', items: [['/settings', 'Compensation Plan', '⚙'], ['/binary', 'Binary & BV', '⚖'], ['/ranks', 'Ranks', '🎖'], ['/closings', 'Weekly Matching', '📅'], ['/monthly', 'Monthly Closing', '🗓'], ['/payouts', 'Payouts', '💸'], ['/emi', 'EMI Claims', '🚗'], ['/rewards', 'Rewards', '🏆']] },
  { group: 'System', items: [['/notifications', 'Notifications', '🔔'], ['/app-release', 'App update', '📲'], ['/staff', 'Staff', '🛡'], ['/audit', 'Audit Log', '📜']] },
] as const;

const dveNav = (head: boolean) => [
  { group: 'DVE Automation', items: [['/dispatch', 'Dispatch & LR', '🚚'], ...(head ? [['/dve-account', 'Account with Real Automation', '📒'], ['/staff', 'My team', '🛡']] : [])] },
] as { group: string; items: string[][] }[];

export default function App() {
  const { session, admin, ready, signOut } = useAuth();
  const [menu, setMenu] = useState(false);
  const loc = useLocation();
  useEffect(() => setMenu(false), [loc.pathname]);

  if (!ready) return <div className="center-screen"><Spinner /></div>;
  if (!session) return <Login />;
  if (!admin) {
    return (
      <div className="center-screen">
        <div className="card narrow">
          <h3>No admin access</h3>
          <p className="muted">{session.user.email} is not an active admin. Ask a super admin to add you under Staff.</p>
          <button className="btn" onClick={signOut}>Sign out</button>
        </div>
      </div>
    );
  }

  return (
    <div className={`shell ${menu ? 'menu-open' : ''}`}>
      <aside className="side">
        <div className="side-brand"><img src="/logo-horizontal-on-dark.svg" alt="Real Automation" /></div>
        <nav>
          {(isDveRole(admin.role) ? dveNav(admin.role === 'dve_admin') : (nav as unknown as { group: string; items: string[][] }[])).map((g) => (
            <div key={g.group} className="nav-group">
              <p>{g.group}</p>
              {g.items.map(([to, text, icon]) => (
                <NavLink key={to} to={to} end={to === '/'}><span className="ni">{icon}</span>{text}</NavLink>
              ))}
            </div>
          ))}
        </nav>
        <div className="side-foot">
          <div><strong>{admin.full_name}</strong><small>{admin.role.replace('_', ' ')}</small></div>
          <button className="btn ghost sm light" onClick={signOut}>Sign out</button>
        </div>
      </aside>
      <div className="scrim" onClick={() => setMenu(false)} />
      <main className="main">
        <header className="topbar">
          <button className="icon-btn burger" onClick={() => setMenu(true)} aria-label="Open menu">☰</button>
          <span className="muted">{isDveRole(admin.role) ? 'DVE Automation Panel' : 'Super Admin Panel'}</span>
        </header>
        {isDveRole(admin.role) ? (
          <Routes>
            <Route path="/dispatch" element={<Dispatch />} />
            {admin.role === 'dve_admin' && <Route path="/dve-account" element={<DveAccount />} />}
            {admin.role === 'dve_admin' && <Route path="/staff" element={<Staff />} />}
            <Route path="*" element={<Navigate to="/dispatch" />} />
          </Routes>
        ) : (
          <Routes>
          <Route path="/" element={<Dashboard />} />
          <Route path="/consultants" element={<Consultants />} />
          <Route path="/consultants/:id" element={<ConsultantDetail />} />
          <Route path="/genealogy" element={<Genealogy />} />
          <Route path="/genealogy/:id" element={<Genealogy />} />
          <Route path="/orders" element={<Orders />} />
          <Route path="/points" element={<Points />} />
          <Route path="/products" element={<Products />} />
          <Route path="/closings" element={<Closings />} />
          <Route path="/payouts" element={<Payouts />} />
          <Route path="/emi" element={<EmiClaims />} />
          <Route path="/rewards" element={<Rewards />} />
          <Route path="/leads" element={<Leads />} />
          <Route path="/notifications" element={<Notifications />} />
          <Route path="/settings" element={<Settings />} />
          <Route path="/ranks" element={<Ranks />} />
          <Route path="/monthly" element={<MonthlyClosing />} />
          <Route path="/staff" element={<Staff />} />
          <Route path="/audit" element={<AuditLog />} />
          <Route path="/quotes" element={<Quotes />} />
          <Route path="/binary" element={<Binary />} />
          <Route path="/duplicates" element={<Duplicates />} />
          <Route path="/app-release" element={<AppRelease />} />
          <Route path="/packages" element={<Packages />} />
          <Route path="/dispatch" element={<Dispatch />} />
          <Route path="/dve-account" element={<DveAccount />} />
          <Route path="/emails" element={<Emails />} />
          <Route path="*" element={<Navigate to="/" />} />
        </Routes>
        )}
      </main>
    </div>
  );
}
