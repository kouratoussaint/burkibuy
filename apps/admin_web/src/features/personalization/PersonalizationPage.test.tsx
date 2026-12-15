import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { makeGlb, validGltf } from './glbFixture'
import { PersonalizationPage } from './PersonalizationPage'

const permissions = new Set<string>(['zones.manage'])
vi.mock('../../app/session-context', () => ({
  useSession: () => ({ permissions, session: null, loading: false, permissionsLoading: false, signOut: vi.fn() }),
}))
const catalog = vi.hoisted(() => ({ listProductOptions: vi.fn(), listVariants: vi.fn() }))
vi.mock('../catalog/api', () => catalog)
const zones = vi.hoisted(() => ({ listZones: vi.fn(), listTechniques: vi.fn(), saveZone: vi.fn(), setZoneStatus: vi.fn(), deleteDraftZone: vi.fn() }))
vi.mock('./zonesApi', async (orig) => ({ ...(await orig<typeof import('./zonesApi')>()), ...zones }))
const tpl = vi.hoisted(() => ({
  listCollections: vi.fn(),
  listTemplates: vi.fn(),
  saveCollection: vi.fn(),
  deleteCollection: vi.fn(),
  saveTemplate: vi.fn(),
  publishTemplate: vi.fn(),
  setTemplateStatus: vi.fn(),
  deleteTemplate: vi.fn(),
}))
vi.mock('./templatesApi', async (orig) => ({ ...(await orig<typeof import('./templatesApi')>()), ...tpl }))
const model3d = vi.hoisted(() => ({ getProductModel3d: vi.fn(), setProductModel3d: vi.fn(), uploadProductModel3d: vi.fn() }))
vi.mock('./models3dApi', async (orig) => ({ ...(await orig<typeof import('./models3dApi')>()), ...model3d }))

const PRODUCT = '20000000-0000-4000-8000-000000000001'
const zone = {
  id: '40000000-0000-4000-8000-000000000001',
  product_id: PRODUCT,
  variant_id: null,
  code: 'poitrine-centre',
  name: 'Poitrine (centrale)',
  face: 'front' as const,
  width_mm: 280,
  height_mm: 360,
  safe_margin_mm: 10,
  allowed_element_types: ['text' as const, 'image' as const],
  notes: null,
  position: 1,
  version: 2,
  status: 'draft' as const,
  zone_techniques: [] as { technique_code: string }[],
}

function renderPage(url = `/personnalisation?produit=${PRODUCT}`) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[url]}>
        <PersonalizationPage />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('Personnalisation – Zones (lot 4.2, maquette ADM-06)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    permissions.add('zones.manage')
    catalog.listProductOptions.mockResolvedValue([{ id: PRODUCT, name: 'T-shirt unisexe', status: 'published' }])
    catalog.listVariants.mockResolvedValue([])
    zones.listZones.mockResolvedValue([zone])
    zones.listTechniques.mockResolvedValue([
      { code: 'sublimation', name: 'Sublimation', active: true },
      { code: 'dtf', name: 'DTF', active: true },
    ])
    zones.saveZone.mockResolvedValue(zone.id)
    model3d.getProductModel3d.mockResolvedValue(null)
    model3d.setProductModel3d.mockResolvedValue(undefined)
    model3d.uploadProductModel3d.mockResolvedValue(undefined)
  })

  it('aperçu 3D : choix d\'un modèle provisoire pour le produit, puis retour à l\'aperçu 2D', async () => {
    renderPage()
    const select = await screen.findByLabelText('Modèle 3D de l\'article')
    await waitFor(() => expect(select).not.toBeDisabled())
    expect(screen.getByRole('option', { name: 'Mug (provisoire)' })).toBeInTheDocument()
    fireEvent.change(select, { target: { value: 'mug' } })
    await waitFor(() => expect(model3d.setProductModel3d).toHaveBeenCalledWith(PRODUCT, 'mug', undefined))
    expect(await screen.findByText('Modèle 3D enregistré.')).toBeInTheDocument()
    fireEvent.change(select, { target: { value: '' } })
    await waitFor(() => expect(model3d.setProductModel3d).toHaveBeenCalledWith(PRODUCT, null, undefined))
  })

  it('aperçu 3D : dépôt du modèle de l\'atelier, contrôlé avant envoi', async () => {
    renderPage()
    const input = await screen.findByLabelText('Fichier GLB')
    // Fichier refusé : pas de matériau « impression »
    const bad = new File([makeGlb({ ...validGltf(), materials: [{ name: 'tissu' }] })], 'tshirt.glb')
    fireEvent.change(input, { target: { files: [bad] } })
    expect(await screen.findByText(/Aucun matériau nommé « impression »/)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Enregistrer ce modèle' })).not.toBeInTheDocument()
    // Fichier conforme
    const good = new File([makeGlb(validGltf(1500))], 'tshirt-atelier.glb')
    fireEvent.change(input, { target: { files: [good] } })
    expect(await screen.findByText(/1 500 triangles/)).toBeInTheDocument()
    const save = screen.getByRole('button', { name: 'Enregistrer ce modèle' })
    expect(save).toBeDisabled()
    fireEvent.change(screen.getByLabelText('Type d\'article'), { target: { value: 'tshirt' } })
    fireEvent.click(save)
    await waitFor(() => expect(model3d.uploadProductModel3d).toHaveBeenCalled())
    expect(model3d.uploadProductModel3d.mock.calls[0]?.[0]).toMatchObject({ productId: PRODUCT, key: 'tshirt', layout: null, file: good })
    expect(await screen.findByText('Modèle de l’atelier enregistré.')).toBeInTheDocument()
  })

  it('aperçu 3D : modèle de l\'atelier en place, remplacé par un modèle provisoire', async () => {
    model3d.getProductModel3d.mockResolvedValue({
      key: 'tshirt',
      storagePath: `${PRODUCT}/a0000000-0000-4000-8000-000000000001.glb`,
      fileName: 'tshirt-atelier.glb',
      fileSize: 834512,
      layoutFromFile: false,
      layout: null,
      credit: { title: 'T Shirt', author: 'funlab117', license: 'CC-BY-4.0' },
    })
    renderPage()
    expect(await screen.findByRole('option', { name: 'Modèle de l\'atelier : tshirt-atelier.glb (0,8 Mo)' })).toBeInTheDocument()
    expect(screen.getByText(/disposées comme le modèle « Tee-shirt »/)).toBeInTheDocument()
    expect(screen.getByText(/Crédit affiché au client : « T Shirt » — funlab117 — licence CC-BY-4.0/)).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Modèle 3D de l\'article'), { target: { value: 'tshirt' } })
    await waitFor(() =>
      expect(model3d.setProductModel3d).toHaveBeenCalledWith(PRODUCT, 'tshirt', `${PRODUCT}/a0000000-0000-4000-8000-000000000001.glb`),
    )
  })

  it('liste les zones du produit : dimensions en mm et en cm, version, statut', async () => {
    renderPage()
    expect(await screen.findByText('Poitrine (centrale)')).toBeInTheDocument()
    expect(screen.getByText('280 × 360 mm')).toBeInTheDocument()
    expect(screen.getByText('L : 28 cm · H : 36 cm')).toBeInTheDocument()
    expect(screen.getByText('poitrine-centre · v2')).toBeInTheDocument()
    expect(screen.getByText('Brouillon')).toBeInTheDocument()
  })

  it('position sur l\'article : réglée sur la face du modèle 3D et enregistrée', async () => {
    model3d.getProductModel3d.mockResolvedValue({ key: 'tshirt', storagePath: null, fileName: null, fileSize: null, layoutFromFile: false, layout: null })
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: 'Modifier' }))
    const vertical = await screen.findByLabelText(/Vertical/)
    fireEvent.change(vertical, { target: { value: '0.7' } })
    expect(screen.getByLabelText(/Vertical/)).toHaveValue('0.7')
    // Trop bas : la zone (moitié de la hauteur de la face) est ramenée sur la face.
    fireEvent.change(vertical, { target: { value: '0.95' } })
    expect(screen.getByLabelText(/Vertical/)).toHaveValue('0.75')
    fireEvent.change(screen.getByLabelText(/Vertical/), { target: { value: '0.7' } })
    // Formulaire valide (une valeur hors du pas d'un curseur bloquerait l'envoi dans le navigateur).
    expect((screen.getByRole('dialog') as HTMLFormElement).checkValidity()).toBe(true)
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(zones.saveZone).toHaveBeenCalled())
    const [input] = zones.saveZone.mock.calls[0] as [Record<string, unknown>]
    // Poitrine 280 × 360 mm sur une face de 720 × 720 mm, centrée à 70 % de la hauteur.
    expect(input.preview_box).toEqual({ x: 0.3056, y: 0.45, w: 0.3889, h: 0.5 })
  })

  it('une zone sans technique ne peut pas être activée', async () => {
    renderPage()
    expect(await screen.findByRole('button', { name: 'Activer' })).toBeDisabled()
  })

  it('création : code proposé, marge contrôlée, techniques enregistrées', async () => {
    renderPage()
    fireEvent.click(await screen.findByRole('button', { name: '+ Ajouter une zone' }))
    fireEvent.change(screen.getByPlaceholderText('Ex. Poitrine (centrale)'), { target: { value: 'Dos (complet)' } })
    expect(screen.getByDisplayValue('dos-complet')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Largeur'), { target: { value: '300' } })
    fireEvent.change(screen.getByLabelText('Hauteur'), { target: { value: '400' } })
    fireEvent.change(screen.getByLabelText('Marge de sécurité'), { target: { value: '200' } })
    expect(screen.getByText(/Dimensions invalides/)).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Marge de sécurité'), { target: { value: '10' } })
    fireEvent.click(screen.getByLabelText('DTF'))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(zones.saveZone).toHaveBeenCalled())
    const [input, techs] = zones.saveZone.mock.calls[0] as [Record<string, unknown>, string[]]
    expect(input).toMatchObject({ code: 'dos-complet', width_mm: 300, height_mm: 400, safe_margin_mm: 10, status: 'draft' })
    expect(techs).toEqual(['dtf'])
  })

  it('sans zones.manage : les zones ne sont pas chargées, l\'onglet Modèles s\'ouvre', async () => {
    permissions.clear()
    permissions.add('templates.manage')
    tpl.listCollections.mockResolvedValue([])
    tpl.listTemplates.mockResolvedValue([])
    renderPage()
    expect(await screen.findByText('Personnalisation – Modèles')).toBeInTheDocument()
    expect(zones.listZones).not.toHaveBeenCalled()
  })
})

const TEMPLATE = {
  id: '90000000-0000-4000-8000-000000000001',
  collection_id: '80000000-0000-4000-8000-000000000001',
  product_id: PRODUCT,
  code: 'drapeau-prenom',
  name: 'Drapeau et prénom',
  description: null,
  customizable: false,
  status: 'published' as const,
  position: 0,
  has_draft: true,
  products: { name: 'T-shirt unisexe' },
  current: { version_no: 2 },
}

describe('Personnalisation – Modèles (lot 4.6, D12)', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    permissions.clear()
    permissions.add('templates.manage')
    catalog.listProductOptions.mockResolvedValue([{ id: PRODUCT, name: 'T-shirt unisexe', status: 'published' }])
    tpl.listCollections.mockResolvedValue([
      { id: TEMPLATE.collection_id, name: 'Africa Style', description: null, position: 0, status: 'published' },
    ])
    tpl.listTemplates.mockResolvedValue([TEMPLATE])
    tpl.saveTemplate.mockResolvedValue(undefined)
    tpl.publishTemplate.mockResolvedValue(3)
  })

  it('liste : produit, collection, boutons D12, version publiée ; pas de publication sans templates.publish', async () => {
    renderPage('/personnalisation')
    expect(await screen.findByText('Drapeau et prénom')).toBeInTheDocument()
    expect(screen.getAllByText('Africa Style').length).toBeGreaterThan(0)
    expect(screen.getByText('« Commander » seul')).toBeInTheDocument()
    expect(screen.getByText('version 2')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Publier le brouillon' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Supprimer' })).toBeNull()
  })

  it('nouveau modèle : code proposé, réglage D12 enregistré', async () => {
    renderPage('/personnalisation')
    fireEvent.click(await screen.findByRole('button', { name: '+ Nouveau modèle' }))
    await screen.findByRole('option', { name: 'T-shirt unisexe' })
    fireEvent.change(screen.getByLabelText('Produit'), { target: { value: PRODUCT } })
    fireEvent.change(screen.getByPlaceholderText('Ex. Drapeau et prénom'), { target: { value: 'Faso Mood' } })
    expect(screen.getByDisplayValue('faso-mood')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('checkbox'))
    expect(screen.getByText(/boutons proposés : « Commander » seul/)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(tpl.saveTemplate).toHaveBeenCalled())
    expect(tpl.saveTemplate.mock.calls[0]?.[0]).toMatchObject({
      product_id: PRODUCT,
      code: 'faso-mood',
      name: 'Faso Mood',
      customizable: false,
      collection_id: null,
    })
  })

  it('publication (templates.publish) : nouvelle version annoncée', async () => {
    permissions.add('templates.publish')
    vi.spyOn(window, 'confirm').mockReturnValue(true)
    renderPage('/personnalisation')
    fireEvent.click(await screen.findByRole('button', { name: 'Publier le brouillon' }))
    expect(await screen.findByText('Version 3 de « Drapeau et prénom » publiée.')).toBeInTheDocument()
    expect(tpl.publishTemplate).toHaveBeenCalledWith(TEMPLATE.id)
  })
})
