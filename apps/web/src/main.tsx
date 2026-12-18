import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter, Route, Routes } from 'react-router-dom';
import { WagmiProvider } from 'wagmi';
import { AppShell } from './components/AppShell';
import { ToastProvider } from './components/Toast';
import { wagmiConfig } from './lib/wagmi';
import { AdminPage } from './pages/Admin';
import { DashboardPage } from './pages/Dashboard';
import { GroupsPage } from './pages/Groups';
import { LandingPage } from './pages/Landing';
import { MyPlansPage } from './pages/MyPlans';
import { ProgramDetailPage } from './pages/ProgramDetail';
import { ProgramsPage } from './pages/Programs';
import { PropertiesPage, PropertyDetailPage } from './pages/Properties';
import './styles.css';

const queryClient = new QueryClient({ defaultOptions: { queries: { staleTime: 4000, retry: 1 } } });

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <WagmiProvider config={wagmiConfig}>
      <QueryClientProvider client={queryClient}>
        <ToastProvider>
          <BrowserRouter>
            <Routes>
              <Route index element={<LandingPage />} />
              <Route path="app" element={<AppShell />}>
                <Route index element={<DashboardPage />} />
                <Route path="programs" element={<ProgramsPage />} />
                <Route path="programs/:id" element={<ProgramDetailPage />} />
                <Route path="plans" element={<MyPlansPage />} />
                <Route path="groups" element={<GroupsPage />} />
                <Route path="properties" element={<PropertiesPage />} />
                <Route path="properties/:id" element={<PropertyDetailPage />} />
                <Route path="admin" element={<AdminPage />} />
                <Route path="*" element={<p>Page not found.</p>} />
              </Route>
              <Route path="*" element={<LandingPage />} />
            </Routes>
          </BrowserRouter>
        </ToastProvider>
      </QueryClientProvider>
    </WagmiProvider>
  </StrictMode>,
);
