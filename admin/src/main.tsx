import React from 'react';
import ReactDOM from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import App from './App';
import { AuthProvider } from './lib/auth';
import { ToastProvider } from './components/ui';
import { configured } from './lib/supabase';
import './styles.css';

const root = ReactDOM.createRoot(document.getElementById('root')!);

if (!configured) {
  root.render(
    <div className="center-screen">
      <div className="card narrow">
        <h3>Setup needed</h3>
        <p className="muted">Add VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY to admin/.env (or your hosting environment variables) and rebuild.</p>
      </div>
    </div>,
  );
} else root.render(
  <React.StrictMode>
    <BrowserRouter>
      <AuthProvider>
        <ToastProvider>
          <App />
        </ToastProvider>
      </AuthProvider>
    </BrowserRouter>
  </React.StrictMode>,
);
