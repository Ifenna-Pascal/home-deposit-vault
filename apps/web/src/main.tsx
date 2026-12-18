import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter, Route, Routes } from 'react-router-dom';
import { WagmiProvider } from 'wagmi';
import { Layout } from './components/Layout';
import { wagmiConfig } from './lib/wagmi';
import { AdminPage } from './pages/Admin';
import { GroupsPage } from './pages/Groups';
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
        <BrowserRouter>
          <Routes>
            <Route element={<Layout />}>
              <Route index element={<ProgramsPage />} />
              <Route path="programs/:id" element={<ProgramDetailPage />} />
              <Route path="plans" element={<MyPlansPage />} />
              <Route path="groups" element={<GroupsPage />} />
              <Route path="properties" element={<PropertiesPage />} />
              <Route path="properties/:id" element={<PropertyDetailPage />} />
              <Route path="admin" element={<AdminPage />} />
              <Route path="*" element={<p>Page not found.</p>} />
            </Route>
          </Routes>
        </BrowserRouter>
      </QueryClientProvider>
    </WagmiProvider>
  </StrictMode>,
);
