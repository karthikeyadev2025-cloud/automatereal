import { createContext, ReactNode, useContext, useEffect, useState } from 'react';
import type { Session } from '@supabase/supabase-js';
import { supabase } from './supabase';

export type AdminProfile = { user_id: string; full_name: string; email: string; role: 'super_admin' | 'admin' | 'finance' | 'support' | 'dve_admin' | 'dve_staff' };
export const isDveRole = (r?: string | null) => r === 'dve_admin' || r === 'dve_staff';

type AuthState = { session: Session | null; admin: AdminProfile | null; ready: boolean; signOut: () => Promise<void> };
const Ctx = createContext<AuthState>({ session: null, admin: null, ready: false, signOut: async () => {} });
export const useAuth = () => useContext(Ctx);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [admin, setAdmin] = useState<AdminProfile | null>(null);
  const [ready, setReady] = useState(false);

  async function loadAdmin(s: Session | null) {
    if (!s) { setAdmin(null); setReady(true); return; }
    const { data } = await supabase.from('admins').select('user_id,full_name,email,role').eq('user_id', s.user.id).eq('is_active', true).maybeSingle();
    setAdmin((data as AdminProfile) ?? null);
    setReady(true);
  }

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => { setSession(data.session); loadAdmin(data.session); });
    const { data: sub } = supabase.auth.onAuthStateChange((_e, s) => { setSession(s); loadAdmin(s); });
    return () => sub.subscription.unsubscribe();
  }, []);

  return (
    <Ctx.Provider value={{ session, admin, ready, signOut: async () => { await supabase.auth.signOut(); } }}>
      {children}
    </Ctx.Provider>
  );
}
