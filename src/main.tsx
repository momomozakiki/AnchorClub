import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import './domain/emailLink' // first: it reads the address before Supabase's code does
import App from './App.tsx'

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
