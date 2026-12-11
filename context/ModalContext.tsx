import React, { createContext, useContext, useState, useCallback, ReactNode } from 'react';

// Define available modal keys for type safety
export type ModalKey =
    | 'leadForm'
    | 'detailView'
    | 'settings'
    | 'report'
    | 'whatsapp'
    | 'email'
    | 'bulkImport'
    | 'bulkTransfer'
    | 'automationChoice'
    | 'activityReport';

interface ModalState {
    isOpen: boolean;
    data?: any; // Generic data payload
}

type ModalsMap = Record<ModalKey, ModalState>;

interface ModalContextType {
    modals: ModalsMap;
    openModal: (key: ModalKey, data?: any) => void;
    updateModalData: (key: ModalKey, dataOrUpdater: any | ((prevData: any) => any)) => void;
    closeModal: (key: ModalKey) => void;
    closeAllModals: () => void;
}

const defaultState: ModalsMap = {
    leadForm: { isOpen: false },
    detailView: { isOpen: false },
    settings: { isOpen: false },
    report: { isOpen: false },
    whatsapp: { isOpen: false },
    email: { isOpen: false },
    bulkImport: { isOpen: false },
    bulkTransfer: { isOpen: false },
    automationChoice: { isOpen: false },
    activityReport: { isOpen: false },
};

const ModalContext = createContext<ModalContextType | undefined>(undefined);

export const ModalProvider: React.FC<{ children: ReactNode }> = ({ children }) => {
    const [modals, setModals] = useState<ModalsMap>(defaultState);

    const openModal = useCallback((key: ModalKey, data?: any) => {
        setModals(prev => ({
            ...prev,
            [key]: { isOpen: true, data }
        }));
    }, []);

    const updateModalData = useCallback((key: ModalKey, dataOrUpdater: any | ((prevData: any) => any)) => {
        setModals(prev => {
            const currentModal = prev[key];
            const nextData = typeof dataOrUpdater === 'function'
                ? dataOrUpdater(currentModal.data)
                : dataOrUpdater;
            return {
                ...prev,
                [key]: { ...currentModal, data: nextData }
            };
        });
    }, []);

    const closeModal = useCallback((key: ModalKey) => {
        setModals(prev => ({
            ...prev,
            [key]: { isOpen: false, data: undefined }
        }));
    }, []);

    const closeAllModals = useCallback(() => {
        setModals(defaultState);
    }, []);

    return (
        <ModalContext.Provider value={{ modals, openModal, updateModalData, closeModal, closeAllModals }}>
            {children}
        </ModalContext.Provider>
    );
};

export const useModal = () => {
    const context = useContext(ModalContext);
    if (!context) {
        throw new Error('useModal must be used within a ModalProvider');
    }
    return context;
};
