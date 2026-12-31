import React from 'react';
import { Moon, Sun } from 'lucide-react';

interface ThemeToggleProps {
  themeMode: 'light' | 'dark';
  onToggle: () => void;
  /** Menampilkan teks label ("Terang"/"Gelap") di samping ikon */
  showLabel?: boolean;
  /** Label penuh untuk halaman login atau drawer */
  fullLabel?: boolean;
  className?: string;
}

/**
 * Tombol pengubah tema (Light / Dark Mode) bergaya icon-square modern
 * mengacu referensi SaaS, dengan animasi ikon Sun/Moon yang halus.
 */
export const ThemeToggle: React.FC<ThemeToggleProps> = ({
  themeMode,
  onToggle,
  showLabel = false,
  fullLabel = false,
  className = '',
}) => {
  const isDark = themeMode === 'dark';
  const nextLabel = isDark ? 'Beralih ke Mode Terang' : 'Beralih ke Mode Gelap';

  return (
    <button
      type="button"
      onClick={onToggle}
      role="switch"
      aria-checked={isDark}
      aria-label={nextLabel}
      title={nextLabel}
      className={`group relative inline-flex h-9 items-center justify-center gap-2 rounded-xl border border-[#e5e7eb] bg-[#f9fafb] text-xs font-semibold text-[#374151] transition-all duration-150 hover:border-[#93c5fd] hover:bg-[#eff6ff] hover:text-[#2563eb] dark:border-slate-700/80 dark:bg-slate-800/80 dark:text-slate-200 dark:hover:border-blue-400/50 dark:hover:bg-slate-800 dark:hover:text-white whitespace-nowrap shrink-0 ${
        showLabel || fullLabel ? 'px-3' : 'w-9'
      } ${className}`}
    >
      <span className="relative flex h-4 w-4 items-center justify-center">
        <Sun
          className={`h-4 w-4 text-amber-500 transition-all duration-300 ease-out ${
            isDark
              ? 'scale-100 rotate-0 opacity-100'
              : 'pointer-events-none absolute scale-0 -rotate-90 opacity-0'
          }`}
        />
        <Moon
          className={`h-4 w-4 text-[#374151] group-hover:text-[#2563eb] transition-all duration-300 ease-out ${
            !isDark
              ? 'scale-100 rotate-0 opacity-100'
              : 'pointer-events-none absolute scale-0 rotate-90 opacity-0'
          }`}
        />
      </span>

      {(showLabel || fullLabel) && (
        <span className={fullLabel ? 'inline' : 'hidden lg:inline'}>
          {isDark
            ? fullLabel
              ? 'Mode Terang'
              : 'Terang'
            : fullLabel
              ? 'Mode Gelap'
              : 'Gelap'}
        </span>
      )}
    </button>
  );
};
