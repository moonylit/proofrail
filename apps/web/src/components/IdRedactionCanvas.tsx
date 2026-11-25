import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type PointerEvent as ReactPointerEvent,
} from 'react';
import { Brush, Eraser, Square, Undo2 } from 'lucide-react';

export interface NormalizedPoint {
  x: number;
  y: number;
}

export type MaskAction =
  | {
      kind: 'stroke';
      points: NormalizedPoint[];
      sizeRatio: number;
    }
  | {
      kind: 'box';
      x: number;
      y: number;
      w: number;
      h: number;
    };

type RedactionTool = 'brush' | 'box';
type BrushSize = 'small' | 'medium' | 'large';

const BRUSH_SIZE_RATIOS: Record<BrushSize, number> = {
  small: 0.022,
  medium: 0.038,
  large: 0.06,
};

function drawMaskAction(
  ctx: CanvasRenderingContext2D,
  action: MaskAction,
  width: number,
  height: number,
) {
  ctx.save();
  ctx.fillStyle = '#09090B';
  ctx.strokeStyle = '#09090B';

  if (action.kind === 'box') {
    const rx = Math.min(action.x, action.x + action.w) * width;
    const ry = Math.min(action.y, action.y + action.h) * height;
    const rw = Math.abs(action.w) * width;
    const rh = Math.abs(action.h) * height;
    ctx.fillRect(rx, ry, rw, rh);
  } else if (action.points.length > 0) {
    const strokePx = Math.max(6, Math.round(Math.min(width, height) * action.sizeRatio));
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.lineWidth = strokePx;

    if (action.points.length === 1) {
      const p = action.points[0];
      ctx.beginPath();
      ctx.arc(p.x * width, p.y * height, strokePx / 2, 0, Math.PI * 2);
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.moveTo(action.points[0].x * width, action.points[0].y * height);
      for (let i = 1; i < action.points.length; i += 1) {
        const prev = action.points[i - 1];
        const curr = action.points[i];
        const midX = ((prev.x + curr.x) / 2) * width;
        const midY = ((prev.y + curr.y) / 2) * height;
        ctx.quadraticCurveTo(prev.x * width, prev.y * height, midX, midY);
      }
      const last = action.points[action.points.length - 1];
      ctx.lineTo(last.x * width, last.y * height);
      ctx.stroke();
    }
  }
  ctx.restore();
}

export async function exportRedactedIdBlob(
  img: HTMLImageElement,
  actions: MaskAction[],
): Promise<Blob> {
  const maxWidth = 1600;
  const scale = img.width > maxWidth ? maxWidth / img.width : 1;
  const offscreen = document.createElement('canvas');
  offscreen.width = Math.max(1, Math.round(img.width * scale));
  offscreen.height = Math.max(1, Math.round(img.height * scale));

  const ctx = offscreen.getContext('2d');
  if (!ctx) {
    throw new Error('Unable to create offscreen canvas for ID export.');
  }

  ctx.drawImage(img, 0, 0, offscreen.width, offscreen.height);
  for (const action of actions) {
    drawMaskAction(ctx, action, offscreen.width, offscreen.height);
  }

  return new Promise<Blob>((resolve, reject) => {
    offscreen.toBlob(
      (b) => (b ? resolve(b) : reject(new Error('Could not encode masked ID image.'))),
      'image/jpeg',
      0.92,
    );
  });
}

interface IdRedactionCanvasProps {
  image: HTMLImageElement;
  actions: MaskAction[];
  onActionsChange: (next: MaskAction[]) => void;
}

export function IdRedactionCanvas({
  image,
  actions,
  onActionsChange,
}: IdRedactionCanvasProps) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const [tool, setTool] = useState<RedactionTool>('brush');
  const [brushSize, setBrushSize] = useState<BrushSize>('medium');
  const [draftAction, setDraftAction] = useState<MaskAction | null>(null);
  const activePointerId = useRef<number | null>(null);

  const renderCanvas = useCallback(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const maxDisplayW = 900;
    const scale = image.width > maxDisplayW ? maxDisplayW / image.width : 1;
    canvas.width = Math.max(1, Math.round(image.width * scale));
    canvas.height = Math.max(1, Math.round(image.height * scale));

    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(image, 0, 0, canvas.width, canvas.height);

    for (const action of actions) {
      drawMaskAction(ctx, action, canvas.width, canvas.height);
    }

    if (draftAction) {
      if (draftAction.kind === 'box') {
        drawMaskAction(ctx, draftAction, canvas.width, canvas.height);
        ctx.save();
        ctx.strokeStyle = '#F59E0B';
        ctx.lineWidth = 2;
        ctx.setLineDash([6, 4]);
        const rx = Math.min(draftAction.x, draftAction.x + draftAction.w) * canvas.width;
        const ry = Math.min(draftAction.y, draftAction.y + draftAction.h) * canvas.height;
        const rw = Math.abs(draftAction.w) * canvas.width;
        const rh = Math.abs(draftAction.h) * canvas.height;
        ctx.strokeRect(rx, ry, rw, rh);
        ctx.restore();
      } else {
        drawMaskAction(ctx, draftAction, canvas.width, canvas.height);
      }
    }
  }, [actions, draftAction, image]);

  useEffect(() => {
    renderCanvas();
  }, [renderCanvas]);

  const getNormalizedPoint = (e: ReactPointerEvent<HTMLCanvasElement>): NormalizedPoint => {
    const rect = e.currentTarget.getBoundingClientRect();
    const nx = Math.min(1, Math.max(0, (e.clientX - rect.left) / Math.max(1, rect.width)));
    const ny = Math.min(1, Math.max(0, (e.clientY - rect.top) / Math.max(1, rect.height)));
    return { x: nx, y: ny };
  };

  const handlePointerDown = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    e.preventDefault();
    activePointerId.current = e.pointerId;
    try {
      e.currentTarget.setPointerCapture(e.pointerId);
    } catch {
      // Ignore synthetic event environments
    }

    const pt = getNormalizedPoint(e);
    if (tool === 'brush') {
      setDraftAction({
        kind: 'stroke',
        points: [pt],
        sizeRatio: BRUSH_SIZE_RATIOS[brushSize],
      });
    } else {
      setDraftAction({
        kind: 'box',
        x: pt.x,
        y: pt.y,
        w: 0,
        h: 0,
      });
    }
  };

  const handlePointerMove = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    if (activePointerId.current !== e.pointerId || !draftAction) return;
    e.preventDefault();
    const pt = getNormalizedPoint(e);

    if (draftAction.kind === 'stroke') {
      const last = draftAction.points[draftAction.points.length - 1];
      if (!last || Math.hypot(pt.x - last.x, pt.y - last.y) >= 0.004) {
        setDraftAction({
          ...draftAction,
          points: [...draftAction.points, pt],
        });
      }
    } else {
      setDraftAction({
        ...draftAction,
        w: pt.x - draftAction.x,
        h: pt.y - draftAction.y,
      });
    }
  };

  const finishDraft = (e: ReactPointerEvent<HTMLCanvasElement>) => {
    if (activePointerId.current !== e.pointerId) return;
    activePointerId.current = null;
    try {
      if (e.currentTarget.hasPointerCapture(e.pointerId)) {
        e.currentTarget.releasePointerCapture(e.pointerId);
      }
    } catch {
      // Ignore release errors
    }

    if (!draftAction) return;
    if (draftAction.kind === 'box') {
      if (Math.abs(draftAction.w) >= 0.015 && Math.abs(draftAction.h) >= 0.015) {
        onActionsChange([...actions, draftAction]);
      }
    } else if (draftAction.points.length >= 1) {
      onActionsChange([...actions, draftAction]);
    }
    setDraftAction(null);
  };

  return (
    <div className="space-y-3 rounded-xl border border-slate-200 bg-slate-50/70 p-3">
      {/* Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="inline-flex rounded-lg border border-slate-200 bg-white p-0.5">
          <button
            type="button"
            onClick={() => setTool('brush')}
            className={`inline-flex items-center gap-1.5 rounded-md px-2.5 py-1 text-xs font-medium transition-colors ${
              tool === 'brush'
                ? 'bg-zinc-950 text-white'
                : 'text-slate-600 hover:text-zinc-950'
            }`}
          >
            <Brush className="h-3.5 w-3.5" />
            <span>Scribble Brush</span>
          </button>
          <button
            type="button"
            onClick={() => setTool('box')}
            className={`inline-flex items-center gap-1.5 rounded-md px-2.5 py-1 text-xs font-medium transition-colors ${
              tool === 'box'
                ? 'bg-zinc-950 text-white'
                : 'text-slate-600 hover:text-zinc-950'
            }`}
          >
            <Square className="h-3.5 w-3.5" />
            <span>Mask Box</span>
          </button>
        </div>

        <div className="flex items-center gap-1.5">
          <button
            type="button"
            disabled={actions.length === 0}
            onClick={() => onActionsChange(actions.slice(0, -1))}
            className="inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2.5 py-1 text-xs font-medium text-zinc-800 hover:bg-slate-50 disabled:opacity-40"
          >
            <Undo2 className="h-3.5 w-3.5" />
            <span>Undo</span>
          </button>
          <button
            type="button"
            disabled={actions.length === 0}
            onClick={() => onActionsChange([])}
            className="inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2.5 py-1 text-xs font-medium text-zinc-800 hover:bg-slate-50 disabled:opacity-40"
          >
            <Eraser className="h-3.5 w-3.5" />
            <span>Clear All</span>
          </button>
        </div>
      </div>

      {/* Brush Size Presets */}
      {tool === 'brush' && (
        <div className="flex items-center gap-2 text-[11px]">
          <span className="font-medium text-slate-600">Brush Size:</span>
          {(['small', 'medium', 'large'] as const).map((sz) => (
            <button
              key={sz}
              type="button"
              onClick={() => setBrushSize(sz)}
              className={`rounded-md px-2 py-0.5 font-medium capitalize ${
                brushSize === sz
                  ? 'bg-zinc-950 text-white'
                  : 'border border-slate-200 bg-white text-slate-700'
              }`}
            >
              {sz}
            </button>
          ))}
        </div>
      )}

      {/* Interactive Canvas */}
      <div className="overflow-hidden rounded-lg border border-slate-300 bg-white">
        <canvas
          ref={canvasRef}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={finishDraft}
          onPointerCancel={finishDraft}
          style={{ touchAction: 'none' }}
          className="block w-full cursor-crosshair select-none"
        />
      </div>

      <p className="text-[11px] text-slate-600">
        Draw or drag directly over your Aadhaar/PAN number to hide it on this device before uploading.{' '}
        <span className="font-mono font-semibold text-zinc-800">
          ({actions.length} mask{actions.length === 1 ? '' : 's'} drawn)
        </span>
      </p>
    </div>
  );
}
