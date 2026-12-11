// hooks/useCRMData.ts
import { useState, useEffect, useCallback, useRef } from 'react';
import { Session } from '@supabase/supabase-js';
import { supabase } from '../lib/supabase';
import { Lead, Profile, Status, Source, Licenciatura, Turno, WhatsAppTemplate, EmailTemplate, DashboardMetrics, QuickFilterType } from '../types';
import { useToast } from '../context/ToastContext';

// Interfaz para los filtros que se enviarán a la BD
export interface DataFilters {
  advisorId: string;
  statusId: string;
  programId: string;
  startDate: string;
  endDate: string;
  searchTerm: string;
  category?: string;
  quickFilter?: QuickFilterType;
  sortColumn?: string;   // columna de ordenamiento server-side
  sortDirection?: 'asc' | 'desc';
  hasUnreadMessages?: boolean; // [NEW] Filter for unread messages
}

export const useCRMData = (session: Session | null, userRole?: 'admin' | 'advisor' | 'moderator', userId?: string) => {
  const { error: toastError, info: toastInfo } = useToast();

  // --- DATOS PRINCIPALES ---
  const [leads, setLeads] = useState<Lead[]>([]);
  const [totalLeads, setTotalLeads] = useState(0); // Total real en base de datos para paginación

  // --- ESTADOS DE PAGINACIÓN Y FILTROS (SERVER-SIDE) ---
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(10);
  const [filters, setFilters] = useState<DataFilters>({
    advisorId: 'all',
    statusId: 'all',
    programId: 'all',
    startDate: '',
    endDate: '',
    searchTerm: '',
    category: 'active',
    quickFilter: null,
    sortColumn: 'registration_date',
    sortDirection: 'desc',
    hasUnreadMessages: false,
  });

  // --- UNREAD WHATSAPP GLOBAL COUNTER ---
  const [unreadWhatsAppCount, setUnreadWhatsAppCount] = useState(0);

  // --- CATÁLOGOS ---
  const [profiles, setProfiles] = useState<Profile[]>([]);
  const [statuses, setStatuses] = useState<Status[]>([]);
  // ... (otros estados)

  const [sources, setSources] = useState<Source[]>([]);
  const [licenciaturas, setLicenciaturas] = useState<Licenciatura[]>([]);
  const [turnos, setTurnos] = useState<Turno[]>([]);
  const [whatsappTemplates, setWhatsappTemplates] = useState<WhatsAppTemplate[]>([]);
  const [emailTemplates, setEmailTemplates] = useState<EmailTemplate[]>([]);
  const [statusCategories, setStatusCategories] = useState<any[]>([]); // [NEW] Metadata de categorías

  // --- ESTADOS DE CARGA ---
  const [loadingData, setLoadingData] = useState(true); // Carga inicial de catálogos
  const [loadingLeads, setLoadingLeads] = useState(false); // Carga de tabla/paginación
  const [catalogsLoaded, setCatalogsLoaded] = useState(false);

  const lastFetchedToken = useRef<string | undefined>(undefined);
  const processedIds = useRef<Set<string>>(new Set());
  const leadsRef = useRef<Lead[]>([]);
  const profilesRef = useRef<Profile[]>([]);

  useEffect(() => {
    leadsRef.current = leads;
  }, [leads]);

  useEffect(() => {
    profilesRef.current = profiles;
  }, [profiles]);

  // Función de utilidad para limpiar texto (cliente)
  const normalizeSearchTerm = (text: string) => {
    return text.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim();
  };

  // 1. CARGAR CATÁLOGOS (Estáticos - Se cargan una sola vez)
  const fetchCatalogs = useCallback(async () => {
    if (!session?.access_token) return;

    try {
      const results = await Promise.allSettled([
        supabase.from('profiles').select('*'),
        supabase.from('statuses').select('*').order('id'),
        supabase.from('sources').select('*'),
        supabase.from('licenciaturas').select('*'),
        supabase.from('whatsapp_templates').select('*'),
        supabase.from('email_templates').select('*'),
        supabase.from('status_categories').select('*').order('order_index'), // [NEW] Fetch categories
        supabase.from('turnos').select('*'),
      ]);

      const getData = <T>(index: number, fallback: T[] = []): T[] => {
        const result = results[index];
        return result.status === 'fulfilled' && result.value.data ? (result.value.data as T[]) : fallback;
      };

      setProfiles(getData<Profile>(0));
      setStatuses(getData<Status>(1));
      setSources(getData<Source>(2));
      setLicenciaturas(getData<Licenciatura>(3));
      setWhatsappTemplates(getData<WhatsAppTemplate>(4));
      setEmailTemplates(getData<EmailTemplate>(5));
      setStatusCategories(getData<any>(6)); // [NEW] Set categories
      setTurnos(getData<Turno>(7));

      setCatalogsLoaded(true);
    } catch (error) {
      console.error('Error fetching catalogs:', error);
      toastError('Error al cargar catálogos.');
    } finally {
      setLoadingData(false);
    }
  }, [session, toastError]);

  // 2. CARGAR LEADS (PAGINACIÓN EN SERVIDOR)
  const fetchLeads = useCallback(async (force = false) => {
    if (!session?.access_token) return;
    // Evitamos cargar leads hasta tener los estados para poder filtrar por categoría correctamente
    if (!catalogsLoaded && !force && filters.category !== 'all') return;

    setLoadingLeads(true);

    try {
      lastFetchedToken.current = session.access_token;

      // Construcción de Query Dinámica
      let query: any;

      if (filters.quickFilter) {
        // [NEW] Server-side Quick Filter using RPC
        const rpcParams = {
          filter_type: filters.quickFilter,
          requesting_user_id: session.user.id
        };
        // @ts-ignore - Supabase types mismatch for RPC
        query = (supabase.rpc('get_quick_filter_leads', rpcParams) as any)
          .select(`
            *,
            appointments(*, created_by(full_name)),
            follow_ups(*, created_by(full_name)),
            status_history(*, created_by(full_name))
          `, { count: 'exact' });
      } else {
        // Standard Query
        query = supabase
          .from('leads')
          .select(`
            *,
            appointments(*, created_by(full_name)),
            follow_ups(*, created_by(full_name)),
            status_history(*, created_by(full_name))
          `, { count: 'exact' });
      }

      // --- FILTROS DE SEGURIDAD (ROL) ---
      if (userRole === 'advisor' && userId) {
        query = query.eq('advisor_id', userId);
      }

      // --- FILTROS DE UI (Aplicados en BD) ---
      if (filters.advisorId !== 'all') query = query.eq('advisor_id', filters.advisorId);
      if (filters.statusId !== 'all') query = query.eq('status_id', filters.statusId);
      if (filters.programId !== 'all') query = query.eq('program_id', filters.programId);
      if (filters.hasUnreadMessages) query = query.eq('has_unread_messages', true);

      // Filtro de Categoría (Usando los IDs de los estados cargados)
      if (filters.category && filters.category !== 'all') {
        const relevantStatusIds = statuses
          .filter(s => s.category === filters.category)
          .map(s => s.id);

        if (relevantStatusIds.length > 0) {
          query = query.in('status_id', relevantStatusIds);
        } else {
          // Caso borde: Si no hay estados para esa categoría, no debería devolver nada.
          // Usamos un ID imposible.
          query = query.eq('status_id', '00000000-0000-0000-0000-000000000000');
        }
      }

      // Filtro de Fechas — convertimos fecha local a UTC correctamente.
      // Usar sufijo Z fijo causaría interpretar como medianoche UTC (≠ medianoche local).
      if (filters.startDate && filters.endDate) {
        const fromUTC = new Date(`${filters.startDate}T00:00:00`).toISOString();
        const toUTC = new Date(`${filters.endDate}T23:59:59.999`).toISOString();
        query = query.gte('registration_date', fromUTC).lte('registration_date', toUTC);
      }

      // Búsqueda de Texto (Usando la nueva columna search_text)
      if (filters.searchTerm) {
        const cleanTerm = normalizeSearchTerm(filters.searchTerm);
        // Usamos ilike sobre la columna search_text optimizada
        query = query.ilike('search_text', `%${cleanTerm}%`);
      }

      // --- PAGINACIÓN ---
      const safePage = Number(page) || 1;
      const safePageSize = Number(pageSize) || 10;
      const from = (safePage - 1) * safePageSize;
      const to = from + safePageSize - 1;

      // Ordenamiento server-side — mapear nombre UI al campo real en BD
      const SERVER_SORT_MAP: Record<string, string> = {
        name: 'first_name',
        registration_date: 'registration_date',
        status_id: 'status_id',
        advisor_id: 'advisor_id',
        email: 'email',
        phone: 'phone',
        source: 'source_id',
        program_id: 'program_id',
      };
      const sortCol = SERVER_SORT_MAP[filters.sortColumn || 'registration_date'] || 'registration_date';
      const sortAsc = filters.sortDirection === 'asc';

      const { data, error, count } = await query
        .order(sortCol, { ascending: sortAsc })
        .range(from, to);

      if (error) throw error;

      // @ts-ignore
      setLeads(data || []);
      setTotalLeads(count || 0);

    } catch (error: any) {
      console.error('Error fetching leads:', error);
      toastError(`Error al cargar leads: ${error.message} `);
    } finally {
      setLoadingLeads(false);
    }
  }, [session, userRole, userId, page, pageSize, filters, toastError, statuses, catalogsLoaded]);

  // --- DASHBOARD METRICS ---
  const [dashboardMetrics, setDashboardMetrics] = useState<DashboardMetrics | null>(null);

  const fetchMetrics = useCallback(async () => {
    if (!session?.access_token) return;

    try {
      const { data, error } = await supabase.rpc('get_dashboard_metrics');
      if (error) throw error;
      setDashboardMetrics(data as unknown as DashboardMetrics);
    } catch (error) {
      console.error('Error fetching metrics:', error);
    }
  }, [session]);

  const fetchUnreadCount = useCallback(async () => {
    if (!session?.access_token) return;
    try {
      let query = supabase.from('leads').select('id', { count: 'exact', head: true }).eq('has_unread_messages', true);
      if (userRole === 'advisor' && userId) {
        query = query.eq('advisor_id', userId);
      }
      const { count, error } = await query;
      if (!error) setUnreadWhatsAppCount(count || 0);
    } catch (error) {
      console.error('Error fetching unread count:', error);
    }
  }, [session, userRole, userId]);

  // Efectos de carga inicial
  useEffect(() => {
    if (!catalogsLoaded) fetchCatalogs();
  }, [catalogsLoaded, fetchCatalogs]);

  useEffect(() => {
    fetchLeads();
    fetchMetrics();
    fetchUnreadCount();
  }, [fetchLeads, fetchMetrics, fetchUnreadCount]);

  // 3. SUSCRIPCIÓN A REALTIME (Adaptada para Paginación)
  useEffect(() => {
    if (!session?.access_token) return;

    const channel = supabase
      .channel('crm_leads_changes')
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'leads' },
        async (payload) => {
          // Refrescar métricas ante cualquier cambio
          fetchMetrics();
          fetchUnreadCount();

          // --- EVENTO INSERT ---
          if (payload.eventType === 'INSERT') {
            const newLead = payload.new as Lead;

            // Filtros de Rol y Duplicados
            if (userRole === 'advisor' && userId && newLead.advisor_id !== userId) return;
            if (processedIds.current.has(newLead.id)) return;

            // Notificación inteligente
            if (page === 1 && !filters.searchTerm) {
              toastInfo('🔔 Nuevo lead recibido. Actualizando lista...');
              // Recarga suave para mostrarlo
              setTimeout(() => fetchLeads(true), 1000);
            } else {
              toastInfo('🔔 Nuevo lead recibido en el sistema.');
            }
          }
          // --- EVENTO UPDATE ---
          else if (payload.eventType === 'UPDATE') {
            const updated = payload.new as Lead;

            // Actualización optimista solo si el lead está visible
            setLeads(prev => {
              const exists = prev.find(l => l.id === updated.id);
              if (exists) {
                return prev.map(l => l.id === updated.id ? {
                  ...l,
                  ...updated,
                  // Mantenemos relaciones (no vienen en el payload de realtime)
                  appointments: l.appointments,
                  follow_ups: l.follow_ups,
                  status_history: l.status_history
                } : l);
              }
              return prev;
            });
          }
          // --- EVENTO DELETE ---
          else if (payload.eventType === 'DELETE') {
            setLeads(prev => prev.filter(l => l.id !== payload.old.id));
          }
        }
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'follow_ups' },
        (payload) => {
          if (payload.eventType === 'INSERT') {
            const newNote = payload.new as any;
            if (!newNote?.lead_id || !newNote?.id) return;

            const authorObj = profilesRef.current.find(p => p.id === newNote.created_by) || null;
            const hydratedNote = {
              ...newNote,
              created_by: authorObj ? { full_name: authorObj.full_name } : newNote.created_by
            };

            setLeads(prev => prev.map(l => {
              if (l.id !== newNote.lead_id) return l;
              const currentNotes = l.follow_ups || [];
              if (currentNotes.some(f => f.id === newNote.id)) return l;
              return {
                ...l,
                follow_ups: [...currentNotes, hydratedNote]
              };
            }));
            fetchMetrics();
          } else if (payload.eventType === 'DELETE') {
            const deletedId = payload.old?.id;
            if (!deletedId) return;
            setLeads(prev => prev.map(l => ({
              ...l,
              follow_ups: (l.follow_ups || []).filter(f => f.id !== deletedId)
            })));
            fetchMetrics();
          }
        }
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [session, userRole, userId, page, filters, fetchLeads, toastInfo, fetchMetrics]);

  // --- HELPERS LOCALES ---

  const updateLocalLead = useCallback((updatedLead: Lead) => {
    setLeads(prev => prev.map(l => {
      if (l.id !== updatedLead.id) return l;
      return {
        ...l,
        ...updatedLead,
        appointments: updatedLead.appointments ?? l.appointments,
        follow_ups: updatedLead.follow_ups ?? l.follow_ups,
        status_history: updatedLead.status_history ?? l.status_history,
      };
    }));
    fetchMetrics(); // Actualizar métricas al editar
  }, [fetchMetrics]);

  const patchLocalLead = useCallback((leadId: string, updater: (prevLead: Lead) => Lead) => {
    setLeads(prev => prev.map(l => (l.id === leadId ? updater(l) : l)));
    fetchMetrics();
  }, [fetchMetrics]);

  const addLocalLead = useCallback((newLead: Lead) => {
    if (newLead.id) {
      processedIds.current.add(newLead.id);
      setTimeout(() => processedIds.current.delete(newLead.id), 5000);
    }
    // Forzamos recarga para ver el nuevo lead ordenado correctamente
    fetchLeads(true);
    fetchMetrics();
  }, [fetchLeads, fetchMetrics]);

  const removeLocalLead = useCallback((leadId: string) => {
    setLeads(prev => prev.filter(l => l.id !== leadId));
    setTotalLeads(prev => Math.max(0, prev - 1));
    fetchMetrics();
  }, [fetchMetrics]);

  const removeManyLocalLeads = useCallback((leadIds: string[]) => {
    const idsSet = new Set(leadIds);
    setLeads(prev => prev.filter(l => !idsSet.has(l.id)));
    setTotalLeads(prev => Math.max(0, prev - idsSet.size));
    fetchMetrics();
  }, [fetchMetrics]);

  // Helper para resetear a pág 1 al cambiar tamaño
  const handleSetPageSize = (size: number) => {
    setPageSize(size);
    setPage(1);
  };

  const handleSetFilters = (newFilters: Partial<DataFilters>) => {
    setFilters(prev => ({ ...prev, ...newFilters }));
    setPage(1);
  };

  return {
    loadingData, // Carga inicial
    loadingLeads, // Carga de tabla
    leads,
    totalLeads, // Total para paginación UI
    page,
    pageSize,
    setPage,
    setPageSize: handleSetPageSize,
    filters,
    setFilters: handleSetFilters,

    profiles,
    statuses,
    sources,
    licenciaturas,
    turnos,
    whatsappTemplates,
    emailTemplates,
    setProfiles,
    setStatuses,
    setSources,
    setLicenciaturas,
    setTurnos,
    setWhatsappTemplates,
    setEmailTemplates,
    statusCategories, // [NEW]
    setStatusCategories,

    dashboardMetrics, // <--- EXPOSED
    unreadWhatsAppCount, // <--- EXPOSED

    updateLocalLead,
    patchLocalLead,
    addLocalLead,
    removeLocalLead,
    removeManyLocalLeads,
    refetch: () => { fetchLeads(true); fetchMetrics(); },
    refreshCatalogs: fetchCatalogs,
    checkSetupStatus: async () => {
      try {
        const { data } = await supabase.from('organization_settings').select('setup_completed').limit(1).maybeSingle() as any;
        return data ? !!data.setup_completed : false;
      } catch (error) {
        console.error("Error checking setup status (offline/error), defaulting to true:", error);
        return true; // Default to TRUE to prevent blocking user if offline
      }
    }
  };
};