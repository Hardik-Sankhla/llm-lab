"""Tests for llm-lab core functionality."""

import pytest


def test_import() -> None:
    """Verify package can be imported."""
    import llm_lab

    assert llm_lab is not None


def test_main_function() -> None:
    """Verify main function exists and runs."""
    from llm_lab import main

    # Should not raise
    main()


def test_environment_setup() -> None:
    """Verify critical dependencies are available."""
    import numpy as np

    assert np.__version__ is not None

    # Torch may fail to import on systems without CUDA libraries.
    # Transformers also imports torch at import time, so check torch first.
    try:
        import torch

        assert torch.__version__ is not None
    except ImportError as e:
        if "libcublas" in str(e) or "CUDA" in str(e):
            pytest.skip(f"Torch CUDA libraries not available: {e}")
        raise

    import transformers

    assert transformers.__version__ is not None


@pytest.mark.parametrize("shape", [(2, 2), (3, 3), (4, 4)])
def test_matrix_multiply(shape: tuple[int, int]) -> None:
    """Test matrix multiplication with various shapes."""
    import numpy as np

    a = np.random.randn(*shape)
    b = np.random.randn(*shape)
    c = a @ b
    assert c.shape == shape


if __name__ == "__main__":
    pytest.main([__file__, "-v"])