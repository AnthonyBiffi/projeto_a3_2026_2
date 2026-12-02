import { Link } from 'react-router-dom';
import { brand } from '../../config/brand';

export default function PublicHeader() {
  return (
    <header className="flex items-center justify-between border-b border-brand-100 bg-white px-4 py-3 sm:px-6">
      <Link to="/" className="shrink-0 no-underline" aria-label={`${brand.name} - Página inicial`}>
        <img src={brand.logo} alt={brand.name} className="h-16 w-auto sm:h-20" />
      </Link>
      <nav className="flex items-center gap-3 text-sm sm:gap-5" aria-label="Navegação principal">
        <Link to="/paciente" className="hidden font-semibold text-ink/70 no-underline hover:text-brand-700 sm:inline">Área do paciente</Link>
        <Link to="/entrar" className="rounded-lg border border-brand-600 px-3 py-2 font-semibold text-brand-700 no-underline transition hover:bg-brand-50 sm:px-4">Entrar</Link>
      </nav>
    </header>
  );
}
