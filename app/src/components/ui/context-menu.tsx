import { useEffect, type ReactNode } from 'react';

/**
 * Mouse/trackpad context menu (owner request 2026-11-28: "use a context menu to request the missing
 * parts"). The `⋯` action menus stay for keyboard/D-pad; this adds the familiar right-click menu at
 * the pointer position for collections and season rows.
 */
export interface ContextMenuState {
  x: number;
  y: number;
}

export function ContextMenu(props: {
  state: ContextMenuState;
  onClose: () => void;
  children: ReactNode;
  label: string;
}) {
  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') props.onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [props.onClose]);

  return (
    <>
      <button
        type="button"
        aria-label="Close context menu"
        tabIndex={-1}
        className="fixed inset-0 z-40 cursor-default bg-transparent"
        onClick={props.onClose}
        onContextMenu={event => { event.preventDefault(); props.onClose(); }}
      />
      <div
        role="menu"
        aria-label={props.label}
        style={{ top: props.state.y, left: props.state.x }}
        className="fixed z-50 flex min-w-48 flex-col gap-1 rounded-md border border-border-subtle bg-surface-1 p-1 shadow-elevation-3"
      >
        {props.children}
      </div>
    </>
  );
}

export function ContextMenuItem(props: {
  children: ReactNode;
  onSelect: () => void;
  variant?: 'default' | 'primary' | 'danger';
  disabled?: boolean;
}) {
  const tone =
    props.variant === 'primary'
      ? 'text-accent-primary'
      : props.variant === 'danger'
        ? 'text-accent-danger'
        : 'text-text-primary';
  return (
    <button
      type="button"
      role="menuitem"
      disabled={props.disabled}
      onClick={props.onSelect}
      className={`rounded-sm px-2 py-1 text-left text-xs hover:bg-surface-2 disabled:opacity-50 ${tone}`}
    >
      {props.children}
    </button>
  );
}
