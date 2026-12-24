import { createElement } from 'lwc';
import ChangePlanPanel from 'c/changePlanPanel';
import startValidation from '@salesforce/apex/ApiVersionUpdaterController.startValidation';
import checkValidation from '@salesforce/apex/ApiVersionUpdaterController.checkValidation';

jest.mock('@salesforce/apex/ApiVersionUpdaterController.startValidation', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/ApiVersionUpdaterController.checkValidation', () => ({ default: jest.fn() }), { virtual: true });

const item = (n) => ({ id: `item${n}`, fullName: `Class${n}`, artifactType: 'ApexClass', eligibility: 'Eligible', applyStatus: 'Pending' });

async function validate(count) {
    const element = createElement('c-change-plan-panel', { is: ChangePlanPanel });
    element.changePlan = { id: 'plan1', status: 'Draft' };
    element.changeItems = Array.from({ length: count }, (_, n) => item(n));
    const finished = new Promise((resolve) => {
        element.addEventListener('validationcomplete', (event) => resolve(event.detail));
    });
    document.body.appendChild(element);
    await Promise.resolve();
    [...element.shadowRoot.querySelectorAll('lightning-button')]
        .find((b) => (b.label || '').startsWith('Validate Selected'))
        .click();
    await jest.advanceTimersByTimeAsync(20000);
    return finished;
}

describe('c-change-plan-panel validation', () => {
    beforeEach(() => {
        jest.useFakeTimers();
        startValidation.mockImplementation(async ({ selectedItemIds }) => ({
            containerId: 'c1', requestId: 'r1', submittedKeys: selectedItemIds, skippedKeys: [], errors: {}
        }));
    });

    afterEach(() => {
        document.body.replaceChildren();
        jest.useRealTimers();
        jest.resetAllMocks();
    });

    it('sends items in groups of 20 and polls until each group finishes', async () => {
        checkValidation.mockResolvedValueOnce({ isFinished: false }).mockResolvedValue({ isFinished: true, errors: {} });
        const detail = await validate(45);
        expect(startValidation.mock.calls.map(([args]) => args.selectedItemIds.length)).toEqual([20, 20, 5]);
        expect(checkValidation).toHaveBeenCalledTimes(4);
        expect(detail.validatedCount).toBe(45);
    });

    it('never reports an item with an error as validated', async () => {
        checkValidation.mockResolvedValue({ isFinished: true, errors: { item1: 'Line 3: Variable does not exist' } });
        const detail = await validate(3);
        expect(detail.selectedIds).toEqual(['item0', 'item2']);
        expect(detail.errors.item1).toContain('Line 3');
    });
});
