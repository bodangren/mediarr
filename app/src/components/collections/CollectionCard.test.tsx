import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import userEvent from '@testing-library/user-event';
import { CollectionCard } from './CollectionCard';
import type { MovieCollection } from '@/types/collection';

const mockOnToggleMonitored = vi.fn();
const mockOnSearch = vi.fn();
const mockOnEdit = vi.fn();
const mockOnDelete = vi.fn();
const mockOnNavigate = vi.fn();
const mockOnSearchSubtitles = vi.fn();

const mockCollection: MovieCollection = {
  id: 1,
  tmdbCollectionId: 86311,
  name: 'The Avengers Collection',
  overview: 'The Avengers film series produced by Marvel Studios.',
  posterUrl: 'https://via.placeholder.com/300x450?text=Avengers',
  movieCount: 6,
  moviesInLibrary: 5,
  monitored: true,
  movies: [],
};

describe('CollectionCard', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('renders collection card with all elements', () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    expect(screen.getByText('The Avengers Collection')).toBeInTheDocument();
    expect(screen.getByText(/The Avengers film series/)).toBeInTheDocument();
    expect(screen.getByText('5 of 6 movies in library')).toBeInTheDocument();
  });

  it('displays poster image', () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const poster = screen.getByAltText('The Avengers Collection');
    expect(poster).toBeInTheDocument();
    expect(poster).toHaveClass('object-cover');
  });

  it('shows monitoring toggle state correctly', () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const toggleButton = screen.getByLabelText('Disable monitoring');
    expect(toggleButton).toBeInTheDocument();
  });

  it('shows unmonitored state correctly', () => {
    const unmonitoredCollection = { ...mockCollection, monitored: false };

    render(
      <CollectionCard
        collection={unmonitoredCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const toggleButton = screen.getByLabelText('Enable monitoring');
    expect(toggleButton).toBeInTheDocument();
  });

  it('calls onToggleMonitored when toggle button is clicked', async () => {
    const user = userEvent.setup();
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const toggleButton = screen.getByLabelText('Disable monitoring');
    await user.click(toggleButton);

    expect(mockOnToggleMonitored).toHaveBeenCalledWith(1, false);
  });

  it('displays movie count badge', () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    expect(screen.getByText('5/6')).toBeInTheDocument();
  });

  it('calculates and displays progress percentage', () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    expect(screen.getByText('83%')).toBeInTheDocument();
  });

  it('shows hover actions on card hover', async () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const card = screen.getByText('The Avengers Collection').closest('article');
    if (!card) throw new Error('Card not found');

    await userEvent.hover(card);

    expect(screen.getByLabelText(/Search The Avengers Collection/)).toBeInTheDocument();
    expect(screen.getByLabelText(/Edit The Avengers Collection/)).toBeInTheDocument();
    expect(screen.getByLabelText(/Delete The Avengers Collection/)).toBeInTheDocument();
  });

  it('calls onSearch when search button is clicked', async () => {
    const user = userEvent.setup();
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const card = screen.getByText('The Avengers Collection').closest('article');
    if (!card) throw new Error('Card not found');

    await userEvent.hover(card);

    const searchButton = screen.getByLabelText(/Search The Avengers Collection/);
    await user.click(searchButton);

    expect(mockOnSearch).toHaveBeenCalledWith(1);
  });

  it('calls onEdit when edit button is clicked', async () => {
    const user = userEvent.setup();
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const card = screen.getByText('The Avengers Collection').closest('article');
    if (!card) throw new Error('Card not found');

    await userEvent.hover(card);

    const editButton = screen.getByLabelText(/Edit The Avengers Collection/);
    await user.click(editButton);

    expect(mockOnEdit).toHaveBeenCalledWith(mockCollection);
  });

  it('calls onDelete when delete button is clicked', async () => {
    const user = userEvent.setup();
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const card = screen.getByText('The Avengers Collection').closest('article');
    if (!card) throw new Error('Card not found');

    await userEvent.hover(card);

    const deleteButton = screen.getByLabelText(/Delete The Avengers Collection/);
    await user.click(deleteButton);

    expect(mockOnDelete).toHaveBeenCalledWith(1);
  });

  it('handles missing poster with fallback', () => {
    const collectionWithoutPoster = { ...mockCollection, posterUrl: undefined };

    render(
      <CollectionCard
        collection={collectionWithoutPoster}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
      />
    );

    const poster = screen.getByAltText('The Avengers Collection');
    expect(poster).toHaveAttribute('src', '/images/placeholder-poster.png');
  });

  it('calls onNavigate when poster image is clicked', async () => {
    const user = userEvent.setup();
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
        onNavigate={mockOnNavigate}
      />
    );

    const poster = screen.getByAltText('The Avengers Collection');
    await user.click(poster);

    expect(mockOnNavigate).toHaveBeenCalledWith(1);
  });

  it('calls onNavigate when title is clicked', async () => {
    const user = userEvent.setup();
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
        onNavigate={mockOnNavigate}
      />
    );

    const title = screen.getByText('The Avengers Collection');
    await user.click(title);

    expect(mockOnNavigate).toHaveBeenCalledWith(1);
  });

  it('offers Request missing parts from the right-click context menu', async () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
        onNavigate={mockOnNavigate}
      />,
    );

    fireEvent.contextMenu(screen.getByRole('article'));

    const menu = screen.getByRole('menu', { name: /The Avengers Collection actions/ });
    expect(menu).toBeInTheDocument();
    expect(screen.getByRole('menuitem', { name: 'Request missing parts' })).toBeInTheDocument();
    expect(screen.getByRole('menuitem', { name: 'Open collection' })).toBeInTheDocument();

    fireEvent.click(screen.getByRole('menuitem', { name: 'Request missing parts' }));
    expect(mockOnSearch).toHaveBeenCalledWith(1);
    expect(screen.queryByRole('menu')).not.toBeInTheDocument();
  });

  it('offers collection-wide subtitle search from the context menu', () => {
    render(
      <CollectionCard
        collection={mockCollection}
        onToggleMonitored={mockOnToggleMonitored}
        onSearch={mockOnSearch}
        onSearchSubtitles={mockOnSearchSubtitles}
        onEdit={mockOnEdit}
        onDelete={mockOnDelete}
        onNavigate={mockOnNavigate}
      />,
    );

    fireEvent.contextMenu(screen.getByRole('article'));
    fireEvent.click(screen.getByRole('menuitem', { name: 'Search subtitles' }));

    expect(mockOnSearchSubtitles).toHaveBeenCalledWith(1);
  });
});
