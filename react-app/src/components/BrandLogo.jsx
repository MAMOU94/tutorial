import React from 'react';

const StartingRLogo = ({ size = 64, isLight = false, compact = false }) => {
  if (compact) {
    // Circle-free "R" mark for small sizes (e.g. the sidebar).
    // Scaled up to fill the viewBox and uses bold strokes so it stays visually clear
    // without the circular badge, even at 24px.
    const rFill = isLight ? '#31333c' : '#d5d6dc';
    const detailColor = isLight ? '#f2f2f6' : '#24262d';

    return (
      <svg
        width={size}
        height={size}
        viewBox="0 0 100 100"
        fill="none"
        aria-label="R logo"
        className="select-none"
        shapeRendering="geometricPrecision"
      >
        {/* Outline octagon around the R */}
        <path
          d="M31.36 5H68.64L95 31.36V68.64L68.64 95H31.36L5 68.64V31.36Z"
          fill="none"
          stroke={rFill}
          strokeWidth="4"
          strokeLinejoin="round"
        />
        <g transform="translate(50 50) scale(1) translate(-50 -50)">
          {/* Bold geometric R with transparent inner counter cutout (even-odd fill) */}
          <path
            fillRule="evenodd"
            d="M29 22H54.5C64.8 22 71.5 28.1 71.5 37.3C71.5 44.3 67.3 49.5 60.2 51.5L73.2 77H58.8L47.3 53.3H42.2V77H29V22Z M42.2 33.2V43.4H53.4C57.6 43.4 60.1 41.3 60.1 38.3C60.1 35.3 57.6 33.2 53.4 33.2H42.2Z"
            fill={rFill}
            stroke={rFill}
            strokeWidth="1"
            strokeLinejoin="round"
          />

          {/* Top-left large gear */}
          <g transform="translate(35.8 30.8)" stroke={detailColor} fill="none">
            <circle cx="0" cy="0" r="3.8" strokeWidth="2" />
            <circle cx="0" cy="0" r="1.2" fill={detailColor} stroke="none" />
            <path
              d="M0-6.2V-4M0 4V6.2M-6.2 0H-4M4 0H6.2M-4.4-4.4L-2.9-2.9M2.9 2.9L4.4 4.4M4.4-4.4L2.9-2.9M-2.9 2.9L-4.4 4.4"
              strokeWidth="2.1"
              strokeLinecap="round"
            />
          </g>

          {/* Magnifying glass */}
          <g stroke={detailColor} strokeLinecap="round">
            <circle cx="57.4" cy="27.6" r="3.7" strokeWidth="2" />
            <path d="M60.2 30.4L63.6 33.8" strokeWidth="2.5" />
          </g>

          {/* Right-side bar chart */}
          <g fill={detailColor}>
            <rect x="61.8" y="42.2" width="2.6" height="4.6" rx="0.6" />
            <rect x="65.1" y="39.4" width="2.6" height="7.4" rx="0.6" />
            <path d="M60.8 47H68" stroke={detailColor} strokeWidth="1.8" strokeLinecap="round" />
          </g>

          {/* Mid-left rising chart */}
          <g fill={detailColor}>
            <rect x="31" y="53.2" width="2.9" height="4.4" rx="0.5" />
            <rect x="34.9" y="51" width="2.9" height="6.6" rx="0.5" />
            <rect x="38.8" y="48.6" width="2.9" height="9" rx="0.5" />
            <path d="M30.4 57.6H41.6" stroke={detailColor} strokeWidth="1.6" strokeLinecap="round" />
          </g>

          {/* Crossbar network graph */}
          <g stroke={detailColor} strokeWidth="1.9" strokeLinecap="round">
            <path d="M45 51.4L49 49L52.8 52.2L56.6 49" />
            <circle cx="45" cy="51.4" r="2" fill={detailColor} stroke="none" />
            <circle cx="49" cy="49" r="2" fill={detailColor} stroke="none" />
            <circle cx="52.8" cy="52.2" r="2" fill={detailColor} stroke="none" />
            <circle cx="56.6" cy="49" r="2" fill={detailColor} stroke="none" />
          </g>

          {/* Bottom-left molecular link */}
          <g stroke={detailColor} strokeWidth="2" strokeLinecap="round">
            <path d="M32.4 71.6L38.8 65.4" />
            <circle cx="32.4" cy="71.6" r="2.1" fill={detailColor} stroke="none" />
            <circle cx="38.8" cy="65.4" r="2.1" fill={detailColor} stroke="none" />
          </g>

          {/* Bottom-right gear */}
          <g transform="translate(60.8 67.4)" stroke={detailColor} fill="none">
            <circle cx="0" cy="0" r="4.1" strokeWidth="2" />
            <circle cx="0" cy="0" r="1.3" fill={detailColor} stroke="none" />
            <path
              d="M0-6.4V-4.3M0 4.3V6.4M-6.4 0H-4.3M4.3 0H6.4M-4.5-4.5L-3-3M3 3L4.5 4.5M4.5-4.5L3-3M-3 3L-4.5 4.5"
              strokeWidth="2.1"
              strokeLinecap="round"
            />
          </g>
        </g>
      </svg>
    );
  }

  const ringStroke = isLight ? '#aaaab2' : '#a5a7b0';
  const circleFill = isLight ? '#d6d7dc' : '#c5c6cf';
  const rFill = isLight ? '#f4f4f5' : '#4c4e57';
  const rStroke = isLight ? '#e4e4e7' : '#4c4e57';
  const detailColor = isLight ? '#a5a5ad' : '#e8e8ed';
  const counterFill = circleFill;

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      fill="none"
      aria-label="R logo"
      className="select-none"
    >
      <circle
        cx="50"
        cy="50"
        r="46"
        fill={circleFill}
        stroke={ringStroke}
        strokeWidth="1"
      />
      {/* Bold geometric R */}
      <path
        d="M29 22H54.5C64.8 22 71.5 28.1 71.5 37.3C71.5 44.3 67.3 49.5 60.2 51.5L73.2 77H58.8L47.3 53.3H42.2V77H29V22Z"
        fill={rFill}
        stroke={rStroke}
        strokeWidth="0.9"
        strokeLinejoin="round"
      />
      {/* Inner counter cutout */}
      <path
        d="M42.2 33.2V43.4H53.4C57.6 43.4 60.1 41.3 60.1 38.3C60.1 35.3 57.6 33.2 53.4 33.2H42.2Z"
        fill={counterFill}
      />

      {/* Top-left large gear */}
      <g transform="translate(35.8 30.2)" stroke={detailColor} fill="none">
        <circle cx="0" cy="0" r="3.4" strokeWidth="1.8" />
        <circle cx="0" cy="0" r="1.1" fill={detailColor} stroke="none" />
        <path
          d="M0-5.1V-3.8M0 3.8V5.1M-5.1 0H-3.8M3.8 0H5.1M-3.6-3.6L-2.7-2.7M2.7 2.7L3.6 3.6M3.6-3.6L2.7-2.7M-2.7 2.7L-3.6 3.6"
          strokeWidth="1.45"
          strokeLinecap="round"
        />
      </g>

      {/* Small gear below top-left */}
      <g transform="translate(35.8 39.2)" stroke={detailColor} fill="none">
        <circle cx="0" cy="0" r="1.6" strokeWidth="1.1" />
        <path
          d="M0-2.6V-1.9M0 1.9V2.6M-2.6 0H-1.9M1.9 0H2.6M-1.8-1.8L-1.3-1.3M1.3 1.3L1.8 1.8M1.8-1.8L1.3-1.3M-1.3 1.3L-1.8 1.8"
          strokeWidth="0.95"
          strokeLinecap="round"
        />
      </g>

      {/* Top-middle small gear */}
      <g transform="translate(46.2 27.6)" stroke={detailColor} fill="none">
        <circle cx="0" cy="0" r="1.7" strokeWidth="1.15" />
        <path
          d="M0-2.7V-2M0 2V2.7M-2.7 0H-2M2 0H2.7M-1.9-1.9L-1.4-1.4M1.4 1.4L1.9 1.9M1.9-1.9L1.4-1.4M-1.4 1.4L-1.9 1.9"
          strokeWidth="1"
          strokeLinecap="round"
        />
      </g>

      {/* Magnifying glass */}
      <g stroke={detailColor} strokeWidth="1.45" strokeLinecap="round">
        <circle cx="55.6" cy="27.3" r="2.7" />
        <path d="M57.6 29.3L60.2 31.9" />
      </g>

      {/* Right-side bar chart */}
      <g fill={detailColor}>
        <rect x="61.8" y="42.5" width="1.7" height="3.2" rx="0.3" />
        <rect x="64.3" y="40.3" width="1.7" height="5.4" rx="0.3" />
        <rect x="66.8" y="38.2" width="1.7" height="7.5" rx="0.3" />
        <path d="M61.2 46.2H69.1" stroke={detailColor} strokeWidth="0.9" strokeLinecap="round" />
      </g>

      {/* Mid-left rising chart */}
      <g fill={detailColor}>
        <rect x="31.8" y="54.2" width="1.8" height="3.3" rx="0.3" />
        <rect x="34.5" y="52.4" width="1.8" height="5.1" rx="0.3" />
        <rect x="37.2" y="50.5" width="1.8" height="7" rx="0.3" />
        <path d="M31.2 58H39.6" stroke={detailColor} strokeWidth="0.9" strokeLinecap="round" />
        <path d="M31.6 52.2L34.7 49.7L36.5 50.6L39.1 48" stroke={detailColor} strokeWidth="1" strokeLinecap="round" strokeLinejoin="round" />
        <path d="M37.4 48H39.1V49.7" stroke={detailColor} strokeWidth="1" strokeLinecap="round" strokeLinejoin="round" />
      </g>

      {/* Crossbar network graph */}
      <g stroke={detailColor} strokeWidth="1.15" strokeLinecap="round">
        <path d="M44.5 51.4L48.6 49.1L52.6 52.2L56.4 49.2" />
        <circle cx="44.5" cy="51.4" r="1.2" fill={detailColor} stroke="none" />
        <circle cx="48.6" cy="49.1" r="1.2" fill={detailColor} stroke="none" />
        <circle cx="52.6" cy="52.2" r="1.2" fill={detailColor} stroke="none" />
        <circle cx="56.4" cy="49.2" r="1.2" fill={detailColor} stroke="none" />
      </g>

      {/* Bottom-left molecular link */}
      <g stroke={detailColor} strokeWidth="1.15" strokeLinecap="round">
        <path d="M32.4 71.8L35.4 68.8L38.6 65.4" />
        <path d="M35.4 68.8L38.2 70.6" />
        <circle cx="32.4" cy="71.8" r="1.2" fill={detailColor} stroke="none" />
        <circle cx="35.4" cy="68.8" r="1.2" fill={detailColor} stroke="none" />
        <circle cx="38.6" cy="65.4" r="1.2" fill={detailColor} stroke="none" />
        <circle cx="38.2" cy="70.6" r="1.1" fill={detailColor} stroke="none" />
      </g>

      {/* Bottom-right gears */}
      <g transform="translate(57.8 66.2)" stroke={detailColor} fill="none">
        <circle cx="0" cy="0" r="2.3" strokeWidth="1.35" />
        <circle cx="0" cy="0" r="0.8" fill={detailColor} stroke="none" />
        <path
          d="M0-3.6V-2.6M0 2.6V3.6M-3.6 0H-2.6M2.6 0H3.6M-2.5-2.5L-1.8-1.8M1.8 1.8L2.5 2.5M2.5-2.5L1.8-1.8M-1.8 1.8L-2.5 2.5"
          strokeWidth="1.1"
          strokeLinecap="round"
        />
      </g>
      <g transform="translate(64.2 71.1)" stroke={detailColor} fill="none">
        <circle cx="0" cy="0" r="1.5" strokeWidth="1.05" />
        <path
          d="M0-2.4V-1.7M0 1.7V2.4M-2.4 0H-1.7M1.7 0H2.4M-1.7-1.7L-1.2-1.2M1.2 1.2L1.7 1.7M1.7-1.7L1.2-1.2M-1.2 1.2L-1.7 1.7"
          strokeWidth="0.9"
          strokeLinecap="round"
        />
      </g>
    </svg>
  );
};

export default StartingRLogo;
