import { FormEvent, useState } from 'react';
import { supabase } from '../lib/supabase';

export default function Login() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);
  const [resetSent, setResetSent] = useState(false);

  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr('');
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    if (error) setErr(error.message);
    setBusy(false);
  }

  async function reset() {
    if (!email) return setErr('Enter your email first');
    const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), { redirectTo: window.location.origin });
    if (error) setErr(error.message); else setResetSent(true);
  }

  return (
    <div className="login">
      <div className="login-art">
        <img src="/logo-horizontal-on-dark.svg" alt="Real Automation" />
        <h2>Run the whole network from one place.</h2>
        <p>Consultants, orders, weekly closing, payouts, EMI benefits and rewards.</p>
      </div>
      <form className="login-form" onSubmit={submit}>
        <img src="/app-icon-rounded.svg" alt="" width={56} />
        <h1>Admin sign in</h1>
        <label className="field"><span>Email</span><input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoFocus /></label>
        <label className="field"><span>Password</span><input type="password" value={password} onChange={(e) => setPassword(e.target.value)} required /></label>
        {err && <div className="alert err">{err}</div>}
        {resetSent && <div className="alert ok">Password reset link sent.</div>}
        <button className="btn block" disabled={busy}>{busy ? 'Signing in...' : 'Sign in'}</button>
        <button type="button" className="link" onClick={reset}>Forgot password?</button>
        <p className="login-credit">Designed &amp; developed by Karthikeya Dev · Nikki Technologies</p>
      </form>
    </div>
  );
}
