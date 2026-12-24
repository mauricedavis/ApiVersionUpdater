import { createElement } from 'lwc';
import BackupRestorePanel from 'c/backupRestorePanel';
import getBackupSummaryByPlan from '@salesforce/apex/ApiVersionUpdaterController.getBackupSummaryByPlan';
import getBackupItemsByPlan from '@salesforce/apex/ApiVersionUpdaterController.getBackupItemsByPlan';
import getDeploymentHistory from '@salesforce/apex/ApiVersionUpdaterController.getDeploymentHistory';
import startRestore from '@salesforce/apex/ApiVersionUpdaterController.startRestore';
import checkRestore from '@salesforce/apex/ApiVersionUpdaterController.checkRestore';

jest.mock('@salesforce/apex/ApiVersionUpdaterController.getBackupSummaryByPlan', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/ApiVersionUpdaterController.getBackupItemsByPlan', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/ApiVersionUpdaterController.getDeploymentHistory', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/ApiVersionUpdaterController.startRestore', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/ApiVersionUpdaterController.checkRestore', () => ({ default: jest.fn() }), { virtual: true });

const ROW = { id: 'b1', fullName: 'MyClass', artifactType: 'ApexClass', originalApiVersion: 50, restoreStatus: 'NotRestored' };

async function restore() {
    getBackupSummaryByPlan.mockResolvedValue({ backupCreatedAt: '2026-12-01T00:00:00Z', totalItems: 1 });
    getBackupItemsByPlan.mockResolvedValue([ROW]);
    getDeploymentHistory.mockResolvedValue([]);
    const element = createElement('c-backup-restore-panel', { is: BackupRestorePanel });
    element.planId = 'plan1';
    const toasts = [];
    element.addEventListener('lightning__showtoast', (event) => toasts.push(event.detail));
    document.body.appendChild(element);
    await jest.advanceTimersByTimeAsync(0);
    element.shadowRoot.querySelector('lightning-datatable').dispatchEvent(
        new CustomEvent('rowaction', { detail: { action: { name: 'restore' }, row: ROW } })
    );
    await jest.advanceTimersByTimeAsync(0);
    [...element.shadowRoot.querySelectorAll('lightning-button')].find((b) => b.label === 'Restore').click();
    await jest.advanceTimersByTimeAsync(10000);
    return toasts;
}

describe('c-backup-restore-panel restore', () => {
    beforeEach(() => jest.useFakeTimers());

    afterEach(() => {
        document.body.replaceChildren();
        jest.useRealTimers();
        jest.resetAllMocks();
    });

    it('polls until the restore finishes', async () => {
        startRestore.mockResolvedValue({ containerId: 'c1', requestId: 'r1', errors: {} });
        checkRestore.mockResolvedValueOnce(null).mockResolvedValue({ success: true });
        const toasts = await restore();
        expect(checkRestore).toHaveBeenCalledTimes(2);
        expect(toasts.at(-1).variant).toBe('success');
    });

    it('shows the reason when a restore cannot start', async () => {
        startRestore.mockResolvedValue({ containerId: 'c1', requestId: null, errors: { b1: 'Component not found' } });
        const toasts = await restore();
        expect(checkRestore).not.toHaveBeenCalled();
        expect(toasts.at(-1).variant).toBe('error');
        expect(toasts.at(-1).message).toContain('Component not found');
    });
});
