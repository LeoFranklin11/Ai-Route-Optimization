import numpy as np

# Load trained Q-table
Q = np.load("q_table.npy")

def get_action(state):
    return np.argmax(Q[state])

# Example test
if __name__ == "__main__":
    state = 0
    action = get_action(state)
    print(f"Best action for state {state}: {action}")