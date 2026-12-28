import React from 'react';
import StartingRLogo from './BrandLogo';

const SplashScreen = ({ isLight = false, fading = false }) => (
  <div
    className={`fixed inset-0 z-[9999] flex flex-col items-center justify-center gap-4 transition-opacity duration-500 ${fading ? 'opacity-0' : 'opacity-100'}`}
    style={{
      background: isLight ? '#f6f6f8' : '#181818'
    }}
  >
    <StartingRLogo size={76} isLight={isLight} compact />
    <div className="flex flex-col items-center gap-2.5 select-none">
      <div
        className="splash-rule h-px w-20"
        style={{
          background: isLight
            ? 'linear-gradient(90deg, transparent, rgba(113,113,122,0.4), transparent)'
            : 'linear-gradient(90deg, transparent, rgba(161,161,170,0.35), transparent)'
        }}
      />
      <p
        className="splash-message text-[12px] tracking-[0.2em] font-normal lowercase"
        style={{
          backgroundImage: isLight
            ? 'linear-gradient(110deg, #71717a 0%, #71717a 38%, #18181b 50%, #71717a 62%, #71717a 100%)'
            : 'linear-gradient(110deg, #71717a 0%, #71717a 38%, #e4e4e7 50%, #71717a 62%, #71717a 100%)'
        }}
      >
        just check your <span className="font-serif italic tracking-[0.12em] text-[13.5px]">output</span>
      </p>
    </div>
  </div>
);

export default SplashScreen;
